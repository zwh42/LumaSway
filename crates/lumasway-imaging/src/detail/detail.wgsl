// One output gain per pixel. Each strip includes a three-row read-only apron.
struct Params {
    width: u32, height: u32, top: u32, rows: u32,
    edge: f32, fine: f32, clarity: f32, denoise: u32,
}
@group(0) @binding(0) var<uniform> p: Params;
@group(0) @binding(1) var<storage, read> lumas: array<f32>;
@group(0) @binding(2) var<storage, read_write> gains: array<f32>;

fn sample_luma(x: i32, y: i32) -> f32 {
    let col = u32(clamp(x, 0, i32(p.width) - 1));
    let row = u32(clamp(y, 0, i32(p.height) - 1));
    return lumas[row * p.width + col];
}

@compute @workgroup_size(8, 8)
fn detail(@builtin(global_invocation_id) id: vec3u) {
    if id.x >= p.width || id.y >= p.rows { return; }
    let index = id.y * p.width + id.x;
    let x = i32(id.x);
    let y = i32(id.y + p.top);
    let c = sample_luma(x, y);
    if c <= 1e-6 { gains[index] = 1.0; return; }
    let blur = (sample_luma(x-1, y-1) + sample_luma(x, y-1) + sample_luma(x+1, y-1)
              + sample_luma(x-1, y) + c + sample_luma(x+1, y)
              + sample_luma(x-1, y+1) + sample_luma(x, y+1) + sample_luma(x+1, y+1)) * (1.0 / 9.0);
    var delta = 0.0;
    if abs(p.fine) > 1e-5 {
        let diff = c - blur;
        // Negative gains are reserved for exact CPU resolution near this
        // discontinuity, where float reassociation can flip the branch.
        if p.denoise != 0u && abs(abs(diff) - 0.08) <= 2e-6 * max(1.0, c) {
            gains[index] = -1.0;
            return;
        }
        delta = diff * select(p.fine, p.edge, p.denoise != 0u && abs(diff) > 0.08);
    }
    if abs(p.clarity) > 1e-5 {
        let wide = (sample_luma(x-3, y-3) + sample_luma(x+3, y-3)
                  + sample_luma(x-3, y+3) + sample_luma(x+3, y+3) + blur) * 0.2;
        let mid = min(c, 1.0);
        delta += (c - wide) * p.clarity * max(4.0 * mid * (1.0 - mid), 0.15);
    }
    gains[index] = clamp(max(c + delta, 0.0) / c, 0.0, 4.0);
}
