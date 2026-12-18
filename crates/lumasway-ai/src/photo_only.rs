//! Early feedback for common generation requests. The enforceable boundary is
//! the text-only transport and the closed, locally validated EditPlan contract.
use crate::AiError;
use serde_json::Value;

pub fn check_photo_edit(prompt: &str, model: &str) -> Result<(), AiError> {
    if image_model(model)
        || prompt
            .split(['。', '，', ',', ';', '；', '!', '！', '?', '？', '\n', '.'])
            .any(generation_clause)
    {
        return Err(AiError::PhotoEditsOnly);
    }
    Ok(())
}

fn generation_clause(text: &str) -> bool {
    let lower = text.to_lowercase().replace('’', "'");
    let words = lower.split_whitespace().collect::<Vec<_>>().join(" ");
    let compact = words.replace(' ', "");
    let active = |s: &str, terms: &str| {
        terms.split('|').any(|term| s.match_indices(term).any(|(pos,_)| {
            let prefix = &s[..pos];
            !"不要|请勿|无需|不用|禁止|别|不|不要用ai|不要ai|不用ai|不需要|不允许|禁止ai|no |not |never |don't |without |avoid "
                .split('|').any(|neg| prefix.ends_with(neg))
        }))
    };
    if active(
        &compact,
        "文生图|图生图|生图|扩图|生成式填充|生成式移除|生成式消除|生成式修复|局部重绘|重绘背景|替换背景|换个背景|替换天空|换个天空|换脸|ai绘画|ai画图",
    ) || active(
        &words,
        "text-to-image|image-to-image|text to image|image generation|ai art|generative fill|generative expand|generative remove|outpaint|inpaint|replace the sky|replace the background|swap the sky|swap the background|swap faces|extend the canvas|expand the photo",
    ) {
        return true;
    }
    if ["换背景", "换天空"]
        .iter()
        .any(|v| compact.starts_with(v) || compact.ends_with(&format!("帮我{v}")))
    {
        return true;
    }
    let recipe = "方案|参数|建议|配方|步骤|预设|直方图|调色教程|操作列表"
        .split('|')
        .any(|noun| compact.ends_with(noun));
    if !recipe
        && active(
            &compact,
            "生成一张|生成一个|生成一幅|生成张|生成图|生成照片|生成新|生成背景|生成天空|生成一只|生成一座|从零生成|画一张|画一幅|画一个|画一只|画个|画张|画出|加一只|加一个人|加一轮|加个太阳|添加人物|添加物体|加上月亮|加个月亮",
        )
    {
        return true;
    }
    // Keep ordinary instructions such as “make this photo warmer”,
    // “generate a photo editing plan” and “add contrast to the cat”.
    let tokens: Vec<_> = words.split_whitespace().collect();
    for (i, &verb) in tokens.iter().enumerate() {
        if !matches!(
            verb,
            "generate" | "create" | "make" | "draw" | "paint" | "synthesize" | "add" | "insert"
        ) || i > 0 && matches!(tokens[i - 1], "not" | "don't" | "never" | "without")
        {
            continue;
        }
        let tail = &tokens[i + 1..];
        if matches!(verb, "make" | "add" | "insert")
            && !matches!(
                tail.first(),
                Some(&"a" | &"an" | &"another" | &"new" | &"some")
            )
        {
            continue;
        }
        for (j, &word) in tail.iter().take(9).enumerate() {
            match word {
                "edit" | "edits" | "recipe" | "plan" | "preset" | "look" | "tone" | "style"
                | "adjustments" | "grade" | "effect" | "lighting" | "grain" | "contrast"
                | "color" | "colour" => break,
                "image" | "images" | "picture" | "photo" | "illustration" | "drawing"
                | "painting" | "artwork" | "logo" | "poster" | "landscape" | "portrait" => {
                    if matches!(
                        tail.get(j + 1),
                        Some(
                            &"edit"
                                | &"editing"
                                | &"recipe"
                                | &"plan"
                                | &"preset"
                                | &"look"
                                | &"style"
                                | &"effect"
                        )
                    ) {
                        break;
                    }
                    return true;
                }
                "cat" | "dog" | "moon" | "sun" | "person" | "people" | "bird" | "tree"
                | "building" | "object" | "dragon" | "unicorn" | "mountain" => return true,
                _ => {}
            }
        }
    }
    false
}

pub(crate) fn image_model(model: &str) -> bool {
    let lower = model.trim().to_ascii_lowercase();
    let id = lower.rsplit('/').next().unwrap_or("");
    [
        "gpt-image",
        "chatgpt-image",
        "dall-e",
        "dalle-",
        "imagen-",
        "stable-diffusion",
        "sdxl",
        "flux.1",
        "flux.2",
        "flux-1",
        "flux-2",
        "qwen-image",
        "seedream",
        "nano-banana",
        "imagegen",
        "image-gen",
        "midjourney",
    ]
    .iter()
    .any(|family| id.starts_with(family))
        || (id.starts_with("gemini-") && id.split('-').any(|part| part == "image"))
}

pub(crate) fn declares_image_output(item: &Value) -> bool {
    let image = |s: &str| s.trim() == "image" || s.starts_with("image/");
    [
        "/architecture/output_modalities",
        "/modalities/output",
        "/output_modalities",
    ]
    .iter()
    .any(|path| {
        item.pointer(path)
            .and_then(Value::as_array)
            .is_some_and(|v| v.iter().filter_map(Value::as_str).any(image))
    }) || item
        .pointer("/architecture/modality")
        .and_then(Value::as_str)
        .and_then(|v| v.split_once("->"))
        .is_some_and(|(_, out)| out.split('+').any(image))
        || item
            .pointer("/capabilities/image_output/supported")
            .and_then(Value::as_bool)
            == Some(true)
}

// Reject mixed replies too. A valid-looking recipe must not make a sibling
// generated image or image tool call acceptable, including in streamed events.
pub(crate) fn check_output(value: &Value) -> Result<(), AiError> {
    match value {
        Value::Array(items) => items.iter().try_for_each(check_output),
        Value::Object(fields) => {
            for (key, value) in fields {
                if value.is_null()
                    || value.is_number()
                    || value.as_array().is_some_and(Vec::is_empty)
                {
                    continue;
                }
                if matches!(
                    key.as_str(),
                    "image"
                        | "images"
                        | "image_url"
                        | "imageUrl"
                        | "b64_json"
                        | "output_image"
                        | "image_base64"
                        | "image_generation_call"
                        | "inlineData"
                ) || (key == "type"
                    && value.as_str().is_some_and(|kind| {
                        matches!(
                            kind,
                            "image"
                                | "output_image"
                                | "image_url"
                                | "image_generation"
                                | "image_generation_call"
                        ) || kind.starts_with("response.image_generation_call.")
                    }))
                {
                    return Err(AiError::PhotoEditsOnly);
                }
                check_output(value)?;
            }
            Ok(())
        }
        Value::String(text)
            if text.to_ascii_lowercase().contains("data:image/")
                || text.contains("![") && text.contains("](") =>
        {
            Err(AiError::PhotoEditsOnly)
        }
        _ => Ok(()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{AiInputMode, tests::base_req, transport};

    #[test]
    fn refuse_before_auth_or_offline_fallback() {
        for input in [
            "帮我生成一张猫的照片",
            "给天空加一轮月亮",
            "文生图",
            "AI 扩图",
            "画一幅风景",
            "请提亮，然后用生成式填充",
            "Create a watercolor image of a forest",
            "GENERATE   AN IMAGE",
            "add a cat to the photo",
            "outpaint the edges",
        ] {
            let mut req = base_req(input, AiInputMode::Summary);
            assert!(
                matches!(
                    crate::propose_local_plan_streaming(&req, None),
                    Err(AiError::PhotoEditsOnly)
                ),
                "{input}"
            );
            req.profile = "not-a-connection".into();
            assert!(matches!(
                crate::propose_plan(&req),
                Err(AiError::PhotoEditsOnly)
            ));
        }
        for input in [
            "请生成一个调色方案",
            "生成这张照片的修图建议",
            "不要用 AI 生图，只提亮阴影",
            "不要替换天空，只调色",
            "让天空更暖，保留云层",
            "用原片取样修复污点",
            "Generate a photo editing plan",
            "make this photo pop",
            "Don't generate an image, add some contrast to the cat",
            "Create warm late-afternoon light without turning the shadows orange.",
        ] {
            assert!(check_photo_edit(input, "vision").is_ok(), "{input}");
        }
    }

    #[test]
    fn image_routes_and_models_are_not_edit_providers() {
        for model in [
            "openai/gpt-image-1",
            "dall-e-3",
            "google/gemini-2.5-flash-image-preview",
            "flux.1-dev",
        ] {
            assert!(check_photo_edit("lift shadows", model).is_err());
        }
        for url in [
            "https://example.com/v1/images/generations#",
            "https://example.com/v1/%69mages/edits",
            "http://localhost:8080/sdapi/v1/txt2img/",
        ] {
            assert!(matches!(
                crate::validate_endpoint_security(url),
                Err(AiError::PhotoEditsOnly)
            ));
        }
    }

    #[test]
    fn mixed_media_is_rejected_even_with_an_edit_plan() {
        let req = base_req("lift shadows", AiInputMode::Summary);
        for raw in [
            r#"{"operations":[],"image_url":"https://example.com/output.png"}"#,
            r#"{"summary":"data:image/png;base64,ABC","operations":[]}"#,
            r#"{"operations":[{"op":"set","id":"light.exposure","value":1,"image":"x"}]}"#,
        ] {
            assert!(matches!(
                crate::parse_model_plan_json(raw, &req),
                Err(AiError::PhotoEditsOnly)
            ));
        }
        let openai = br#"data: {"choices":[{"delta":{"content":"{}","images":[{"url":"x"}]}}]}"#;
        let messages = br#"data: {"type":"content_block_start","content_block":{"type":"image"}}"#;
        let responses = br#"data: {"type":"response.output_item.done","item":{"type":"image_generation_call"}}"#;
        assert!(matches!(
            transport::parse_openai_sse_stream(&openai[..], None),
            Err(AiError::PhotoEditsOnly)
        ));
        assert!(matches!(
            transport::parse_anthropic_sse_stream(&messages[..], None),
            Err(AiError::PhotoEditsOnly)
        ));
        assert!(matches!(
            transport::parse_codex_sse_stream(&responses[..]),
            Err(AiError::PhotoEditsOnly)
        ));
    }
}
