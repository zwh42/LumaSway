//! Merge only culling properties. Unknown XML, including nested develop data,
//! stays byte-for-byte intact. Unsupported packets fail closed.
use super::{
    ColorLabel, CullDecision, CullFlag, QualityIssueKind, QualityTriage, is_supported_photo_path,
};
use roxmltree::{Document, ParsingOptions};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};

const RDF: &str = "http://www.w3.org/1999/02/22-rdf-syntax-ns#";
const XMP: &str = "http://ns.adobe.com/xap/1.0/";
const CULL: &str = "https://lumasway.app/ns/cull/1.0/";
const MAX_PACKET: u64 = 16 * 1024 * 1024;

#[derive(Default)]
pub(super) struct SidecarNames {
    scanned: HashSet<PathBuf>,
    // None means two distinct photo names share this directory and stem.
    names: HashMap<PathBuf, Option<String>>,
}

impl SidecarNames {
    fn key(photo: &Path) -> PathBuf {
        photo.with_file_name(photo.file_stem().unwrap_or_default().to_ascii_lowercase())
    }

    pub(super) fn note(&mut self, photo: &Path) {
        let name = photo
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .into_owned();
        self.names
            .entry(Self::key(photo))
            .and_modify(|prev| {
                if prev.as_ref() != Some(&name) {
                    *prev = None;
                }
            })
            .or_insert(Some(name));
    }

    pub(super) fn resolve(&mut self, photo: &Path) -> io::Result<PathBuf> {
        let dir = photo.parent().unwrap_or(Path::new("."));
        if !self.scanned.contains(dir) {
            match fs::read_dir(dir) {
                Ok(entries) => {
                    for entry in entries {
                        let path = entry?.path();
                        if is_supported_photo_path(&path) {
                            self.note(&path);
                        }
                    }
                }
                Err(err) if err.kind() == io::ErrorKind::NotFound => {} // dry run
                Err(err) => return Err(err),
            }
            self.scanned.insert(dir.to_owned());
        }
        let mut qualified = photo.as_os_str().to_owned();
        qualified.push(".xmp");
        let qualified = PathBuf::from(qualified);
        if matches!(self.names.get(&Self::key(photo)), Some(None))
            || qualified.try_exists()?
            || qualified.with_extension("XMP").try_exists()?
        {
            return existing_case(qualified);
        }
        existing_case(photo.with_extension("xmp"))
    }
}

fn existing_case(path: PathBuf) -> io::Result<PathBuf> {
    let upper = path.with_extension("XMP");
    if !path.try_exists()? && upper.try_exists()? {
        return Ok(upper);
    }
    Ok(path)
}

fn snapshot(path: &Path) -> io::Result<Option<String>> {
    let meta = match fs::symlink_metadata(path) {
        Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(None),
        result => result?,
    };
    if !meta.is_file() || meta.permissions().readonly() {
        return Err(io::Error::other("expected a writable regular sidecar"));
    }
    let mut text = String::new();
    fs::File::open(path)?
        .take(MAX_PACKET + 1)
        .read_to_string(&mut text)?;
    if text.len() as u64 > MAX_PACKET {
        return Err(io::Error::other("XMP exceeds 16 MiB"));
    }
    Ok(Some(text))
}

fn publish(path: &Path, previous: Option<&str>, packet: &str) -> io::Result<()> {
    let mut stage = tempfile::NamedTempFile::new_in(path.parent().unwrap_or(Path::new(".")))?;
    stage.write_all(packet.as_bytes())?;
    if previous.is_some() {
        stage
            .as_file()
            .set_permissions(fs::symlink_metadata(path)?.permissions())?;
    }
    stage.as_file().sync_all()?;
    if let Some(original) = previous {
        // An external editor may have saved changes during parsing or I/O.
        if snapshot(path)?.as_deref() != Some(original) {
            return Err(io::Error::other("XMP changed during import; retry"));
        }
        stage.persist(path).map_err(|error| error.error)?;
    } else {
        stage.persist_noclobber(path).map_err(|error| error.error)?;
    }
    Ok(())
}

const EMPTY: &str = r#"<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>
<x:xmpmeta xmlns:x="adobe:ns:meta/">
  <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <rdf:Description rdf:about=""/>
  </rdf:RDF>
</x:xmpmeta>
<?xpacket end="w"?>
"#;

pub(super) fn write(
    path: &Path,
    decision: &CullDecision,
    group_id: &str,
    sharpness: f32,
    triage: &QualityTriage,
) -> io::Result<bool> {
    let original = snapshot(path)?;
    let merged = merge(
        original.as_deref().unwrap_or(EMPTY),
        decision,
        group_id,
        sharpness,
        triage,
    )?;
    if original.as_ref() == Some(&merged) {
        return Ok(false);
    }
    publish(path, original.as_deref(), &merged)?;
    Ok(true)
}

fn parse(source: &str) -> io::Result<Document<'_>> {
    Document::parse_with_options(
        source,
        ParsingOptions {
            nodes_limit: 250_000,
            ..Default::default()
        },
    )
    .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e.to_string()))
}

fn merge(
    source: &str,
    decision: &CullDecision,
    group_id: &str,
    sharpness: f32,
    triage: &QualityTriage,
) -> io::Result<String> {
    let doc = parse(source)?;
    let mut graphs = doc
        .descendants()
        .filter(|node| node.has_tag_name((RDF, "RDF")));
    let graph = graphs
        .next()
        .ok_or_else(|| io::Error::other("missing XMP RDF graph"))?;
    if graphs.next().is_some() {
        return Err(io::Error::other("ambiguous XMP RDF graphs"));
    }
    let descriptions: Vec<_> = graph
        .children()
        .filter(|node| {
            node.has_tag_name((RDF, "Description"))
                && node
                    .attribute((RDF, "about"))
                    .unwrap_or_default()
                    .is_empty()
                && !node.has_attribute((RDF, "nodeID"))
                && !node.has_attribute((RDF, "ID"))
        })
        .collect();
    let first = descriptions
        .first()
        .ok_or_else(|| io::Error::other("missing photo RDF description"))?;
    let label = match decision.color_label {
        ColorLabel::Red => "Red",
        ColorLabel::Yellow => "Yellow",
        ColorLabel::Green => "Green",
        ColorLabel::Blue => "Blue",
        ColorLabel::Purple => "Purple",
        ColorLabel::None => match decision.flag {
            CullFlag::Picked => "Green",
            CullFlag::Rejected => "Red",
            CullFlag::Unflagged => "",
        },
    };
    let flag = match decision.flag {
        CullFlag::Picked => "1",
        CullFlag::Rejected => "-1",
        CullFlag::Unflagged => "0",
    };
    let issues = triage
        .issues
        .iter()
        .map(|issue| match issue.kind {
            QualityIssueKind::OutOfFocus => "out-of-focus",
            QualityIssueKind::MotionBlur => "motion-blur",
            QualityIssueKind::UnclearSubject => "unclear-subject",
            QualityIssueKind::ExposureIssue => "exposure-issue",
            QualityIssueKind::PossibleClosedEyes => "possible-closed-eyes",
        })
        .collect::<Vec<_>>()
        .join(",");
    let rating = decision.rating.min(5).to_string();
    let sharpness = format!("{sharpness:.1}");
    let group = group_id
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&apos;");
    // Default ratings and inferred labels never erase an existing editor's values.
    let fields = [
        (XMP, "Rating", rating.as_str(), decision.rating > 0),
        (
            XMP,
            "Label",
            label,
            decision.color_label != ColorLabel::None,
        ),
        (CULL, "Flag", flag, true),
        (CULL, "GroupId", group.as_str(), true),
        (CULL, "Sharpness", sharpness.as_str(), true),
        (CULL, "TriageIssues", issues.as_str(), true),
    ];
    let mut edits = Vec::new();
    let mut additions = String::new();
    for (uri, preferred) in [(XMP, "xmp"), (CULL, "lumasway")] {
        let mut prefix = first
            .namespaces()
            .find_map(|ns| (ns.uri() == uri).then(|| ns.name()).flatten())
            .map(str::to_owned);
        for &(_, key, value, overwrite) in fields.iter().filter(|field| field.0 == uri) {
            let mut ranges = Vec::new();
            for desc in &descriptions {
                if let Some(attr) = desc.attribute_node((uri, key)) {
                    ranges.push(attr.range_value());
                }
                for child in desc.children().filter(|n| n.has_tag_name((uri, key))) {
                    let Some(text) = child
                        .first_child()
                        .filter(|n| n.is_text() && n.next_sibling().is_none())
                    else {
                        return Err(io::Error::other(format!("unsupported XMP property {key}")));
                    };
                    if child.attributes().len() != 0 {
                        return Err(io::Error::other(format!("qualified XMP property {key}")));
                    }
                    ranges.push(text.range());
                }
            }
            if ranges.len() > 1 {
                return Err(io::Error::other(format!("duplicate XMP property {key}")));
            }
            if let Some(range) = ranges.pop() {
                if overwrite {
                    edits.push((range, value.to_owned()));
                }
            } else if !value.is_empty() {
                let name = prefix.get_or_insert_with(|| {
                    let mut name = preferred.to_owned();
                    while first.lookup_namespace_uri(Some(&name)).is_some() {
                        name.push('_');
                    }
                    additions.push_str(&format!("\n      xmlns:{name}=\"{uri}\""));
                    name
                });
                additions.push_str(&format!("\n      {name}:{key}=\"{value}\""));
            }
        }
    }
    // Insert before the first attribute. Attribute values may themselves contain '>'.
    let start = first.range().start;
    let pos = start
        + source[start..]
            .find(|c: char| c.is_whitespace() || c == '/' || c == '>')
            .ok_or_else(|| io::Error::other("invalid XML element"))?;
    edits.push((pos..pos, additions));
    edits.sort_unstable_by_key(|(range, _)| range.start);
    let mut merged = source.to_owned();
    for (range, value) in edits.into_iter().rev() {
        merged.replace_range(range, &value);
    }
    parse(&merged)?;
    Ok(merged)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ingest::{
        BatchCopyRequest, ImportLayout, ImportScope, ScanOptions, execute_batch_copy,
        scan_and_group_directory,
    };

    #[test]
    fn identical_photo_merges_third_party_xmp_idempotently_and_reports_parse_errors() {
        let tmp = tempfile::tempdir().unwrap();
        let source = tmp.path().join("source");
        let dest = tmp.path().join("dest");
        fs::create_dir_all(&source).unwrap();
        fs::create_dir_all(&dest).unwrap();
        let img = image::RgbImage::new(10, 10);
        img.save(source.join("test.png")).unwrap();
        let photo = dest.join("test.png");
        fs::copy(source.join("test.png"), &photo).unwrap();
        let before = fs::read(&photo).unwrap();
        let xmp = dest.join("test.xmp");
        let packet = r#"<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description xmlns:dc="http://purl.org/dc/elements/1.1/" dc:description="KeepMe"/></rdf:RDF></x:xmpmeta>"#;
        fs::write(&xmp, packet).unwrap();
        let catalog = scan_and_group_directory(&source, &ScanOptions::default()).unwrap();
        let decision = CullDecision {
            item_id: catalog.items[0].id.clone(),
            flag: CullFlag::Picked,
            rating: 4,
            ..Default::default()
        };
        let mut request = BatchCopyRequest {
            destination_dir: dest.display().to_string(),
            layout: ImportLayout::Flat,
            scope: ImportScope::All,
            skip_existing: true,
            write_xmp_sidecars: true,
            write_cull_manifest: false,
            reference_only: false,
            dry_run: true,
            catalog,
            decisions: vec![decision],
        };
        assert_eq!(execute_batch_copy(&request).unwrap().xmp_written, 0);
        assert_eq!(fs::read_to_string(&xmp).unwrap(), packet);
        request.dry_run = false;
        let first = execute_batch_copy(&request).unwrap();
        assert_eq!(first.records[0].status, "skipped-existing");
        assert_eq!(first.xmp_written, 1);
        let merged = fs::read_to_string(&xmp).unwrap();
        assert!(merged.contains("dc:description=\"KeepMe\""));
        assert!(merged.contains("xmp:Rating=\"4\""));
        assert_eq!(fs::read(&photo).unwrap(), before);
        let again = execute_batch_copy(&request).unwrap();
        assert_eq!(again.xmp_written, 0);
        assert!(again.errors.is_empty());
        fs::write(&xmp, "<bad>").unwrap();
        let error = execute_batch_copy(&request).unwrap();
        assert_eq!(error.errors.len(), 1);
        assert_eq!(error.xmp_written, 0);
        assert!(error.records[0].xmp_path.is_none());
        assert_eq!(fs::read_to_string(&xmp).unwrap(), "<bad>");
    }

    #[test]
    fn namespaces_element_form_and_unmanaged_fields_survive() {
        let packet = format!(
            r#"<r:RDF xmlns:r="{RDF}" xmlns:a="{XMP}" xmlns:lumasway="urn:other">
  <r:Description xmlns:crs="urn:develop" crs:Exposure="+1.5" a:Label="Purple">
    <a:Rating>1</a:Rating>
    <crs:ToneCurve><r:Seq><r:li>5, 10</r:li></r:Seq></crs:ToneCurve>
  </r:Description></r:RDF>"#
        );
        let decision = CullDecision {
            rating: 3,
            flag: CullFlag::Picked,
            ..Default::default()
        };
        let result = merge(
            &packet,
            &decision,
            "group<&\"",
            1.,
            &QualityTriage::default(),
        )
        .unwrap();
        assert!(result.contains("<a:Rating>3</a:Rating>"));
        assert!(result.contains("a:Label=\"Purple\""));
        assert!(result.contains(r#"crs:Exposure="+1.5""#));
        assert!(
            result.contains("<crs:ToneCurve><r:Seq><r:li>5, 10</r:li></r:Seq></crs:ToneCurve>")
        );
        assert!(result.contains("lumasway_:GroupId=\"group&lt;&amp;&quot;\""));
        let ambiguous = packet.replace("<a:Rating>", "<a:Rating>2</a:Rating><a:Rating>");
        assert!(merge(&ambiguous, &decision, "", 1., &QualityTriage::default()).is_err());
    }

    #[test]
    fn shared_stems_and_existing_qualified_names_use_distinct_sidecars() {
        let tmp = tempfile::tempdir().unwrap();
        let raw = tmp.path().join("IMG.ARW");
        let jpg = tmp.path().join("IMG.jpg");
        fs::write(&jpg, b"photo").unwrap();
        let mut names = SidecarNames::default();
        names.note(&raw);
        assert_eq!(names.resolve(&raw).unwrap(), tmp.path().join("IMG.ARW.xmp"));
        assert_eq!(names.resolve(&jpg).unwrap(), tmp.path().join("IMG.jpg.xmp"));
        let single = tmp.path().join("only.jpg");
        fs::write(tmp.path().join("only.jpg.xmp"), EMPTY).unwrap();
        assert_eq!(
            names.resolve(&single).unwrap(),
            tmp.path().join("only.jpg.xmp")
        );
    }

    #[test]
    fn external_updates_and_links_are_not_overwritten() {
        let tmp = tempfile::tempdir().unwrap();
        let dest = tmp.path().join("IMG.xmp");
        fs::write(&dest, "newer").unwrap();
        assert!(publish(&dest, Some("earlier"), EMPTY).is_err());
        assert!(publish(&dest, None, EMPTY).is_err());
        #[cfg(unix)]
        {
            let link = tmp.path().join("alias.xmp");
            std::os::unix::fs::symlink(&dest, &link).unwrap();
            assert!(snapshot(&link).is_err());
        }
        assert_eq!(fs::read_to_string(&dest).unwrap(), "newer");
    }
}
