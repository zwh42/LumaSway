# Review a proposal and refine one target

[简体中文](proposal-review.zh-CN.md) · [Providers and sharing](ai-providers-and-subscriptions.md) · [Verification](../planning/proposal-review-verification.md)

## Try a night photograph

1. Open **Protection points** in Agent on Mac or iPhone. Tap a sign to protect highlights, a gray wall to keep it neutral, or a person to lift the subject. Mark up to four areas. Mac can reuse pinned canvas samples. The points refer to the committed frame. Mark them again after changing photos or revisions. They measure results without adding a mask.
2. Optionally choose **Photo skills** or save up to 1,500 characters in **New personal skill**. For example, “Keep the lamp warm. Reduce global warmth if the gray wall shifts.” The app stores personal instructions locally as text. Saving or choosing a skill sends nothing. Keep credentials out of the text.
3. Generate or import a proposal and expand the local check. Changing strength or individual edits refreshes the measurements. If available, try the suggested strength and compare it with the original level. Previews add no history.
4. Choose **Draft a refinement** or **Focus the draft** on a point or numeric control. Check the destination and edit the visible intent, effective numeric targets, measurements and point coordinates. The focus is a model instruction. Check every returned operation. Numeric summaries omit compound values such as curves and masks. Attach images again if needed. Sending is a separate, potentially billable action. iPhone needs a connected model for this step. Offline rules only handle their supported intents.
5. Expand the new proposal to compare measurements. Revisit an earlier proposal in the same conversation and revision if preferred. Timeouts leave the project unchanged. Applying creates one undoable step. Large edits and missed goals prompt for confirmation. Changing strength or operations invalidates the old approval.

By default points stay on the device. Opting to add them to the draft, drafting a measured refinement or granting window control can disclose positions in text or review data. You can remove them from the draft before sending. There is no automatic follow-up or image attachment.

## What the check measures

CLI and native clients use an sRGB render of the current recipe with a 512 px long-edge limit. These preview measurements cannot establish sensor clipping or verify full-resolution gamut. Inspect deliberate effects such as snow, neon and silhouettes visually.

- Flag increases over one percentage point in near white (luma >0.97) or near black (<0.02), or over two points in highly saturated area (HSV S >0.85 and V >0.35). The analysis report uses a separate overClipRatio definition.
- Each sample covers 3% of the width and height, measured in D65 Lab. Changes to geometry, lens settings or framing invalidate point correspondence.
- GUI confirmation uses effective changes over 2 EV exposure, 55 shadow units, 45 warmth units or 2,000 K (5,500 K fallback), crop area below 55% of current, edits to existing local layers, missed goals or lost correspondence.
- When area warnings or missed goals appear, try 75%, 50% and 25% of current strength. Offer the first nonempty edit that clears area warnings and satisfies every goal. Skip geometry, local edits, repairs and looks. Applying still runs the confirmation check.

| Goal | Review condition |
| --- | --- |
| highlights | New L* >96 and increase >1 |
| neutral | Lab chroma increases by >3 |
| brighten | L* increases by <2 |
| shadows | Absolute L* change >6 |
| color | ΔE00 >6 |
| skin | ΔE00 at fixed L* >4 or absolute L* change >12. Explicitly marked by the user |

## CLI and MCP

Start with an existing scene.photoproj. Coordinates run from 0 to 1 from the top left of the current frame. This example uses offline rules to demonstrate the data flow.

```sh
printf '%s\n' '[{"x":0.5,"y":0.5,"goal":"color"}]' > points.json
printf '%s\n' 'Preserve signs and gently lift shadows.' > night.md
lumasway ai plan --profile mock --project scene.photoproj --prompt 'Lift shadows' --skill-file night.md --points points.json --out first.json --json
lumasway review-plan --project scene.photoproj --plan first.json --strength 0.8 --points points.json --json
lumasway ai plan --profile mock --project scene.photoproj --prompt 'Only reduce the shadow adjustment' --refine first.json --strength 0.8 --points points.json --out second.json --json
```

For proposals with edits, ai plan includes result.review and writes only the plan to the output file. Ordinary --points stays local. Explicit --refine adds measurements, numeric targets and any selected points to the request. Use a new output file. --skill-file reads UTF-8 instructions. MCP review_plan takes project, a plan object, strength and a points array. Inspect risks, confirm, checks, comparable and alternative. Project write commands have separate authorization and no GUI confirmation. Hosts should review the changes and obtain consent first.

## Bring in an external proposal

On either device paste JSON containing operations. On iPhone use the text tutorial. The app drops supplied photo IDs and revisions and validates the edits against the open photo.

```json
{"operations":[{"op":"set","id":"light.exposure","value":0.3}]}
```

In the standalone Mac app choose **Window session** to accept one proposal or grant a same-user local client up to ten minutes of preview control. Share the code only with a trusted local client. Keep it out of model prompts, logs and shell history. Send one object to lumasway window --request - --json via stdin or use the full MCP window_agent tool. Send session and action=state to obtain assetId and baseRevision. Include both with stage, operations and optional strength (greater than 0 through 1). One-shot delivery closes the channel on success.

Control mode also accepts review, strength, discard and apply with the same asset and revision. An apply request waits for confirmation on the Mac. Only the session and action are needed for stop. Stop or take over the preview at any time. The channel returns no image files, paths or credentials. Control clients can read review data including sample positions. iPhone and Mac App Store builds have no window channel.
