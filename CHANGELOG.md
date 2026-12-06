# Changelog · 更新记录

## v0.1.1

- Imported raster images now use their embedded RGB or grayscale ICC profile. JPEG, PNG, WebP, and 16-bit TIFF exports embed the selected sRGB or Display P3 profile.
- A failed `.photoproj` manifest update can be retried with the same request ID. Repeating a committed request returns its original revision.

- 栅格图导入时使用嵌入的 RGB 或灰度 ICC。JPEG、PNG、WebP 和 16 位 TIFF 导出会嵌入所选的 sRGB 或 Display P3 配置文件。
- `.photoproj` 清单更新失败后，可用原请求 ID 重试。重复发送已提交的请求仍会返回其原始版本。
