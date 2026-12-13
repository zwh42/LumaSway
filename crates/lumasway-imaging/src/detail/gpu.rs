//! Optional Metal compute pass. Only scalar luminance and gains cross the device
//! boundary. The per-process pipeline and scratch buffers are shared by previews
//! and exports; overlapping jobs can always use the CPU without waiting.
use super::{Detail, ImagingError, check_cancelled};
use rayon::prelude::*;
use std::sync::{
    Arc, Mutex, OnceLock,
    atomic::{AtomicBool, Ordering},
    mpsc,
};
use std::time::Duration;
use wgpu::{Buffer, BufferUsages as Usage};

const MAX_SAMPLES: usize = 4 * 1024 * 1024;
const HALO: usize = 3;
const THREADS: u32 = 8;

struct Engine {
    device: wgpu::Device,
    queue: wgpu::Queue,
    pipeline: wgpu::ComputePipeline,
    failed: Arc<AtomicBool>,
    params: Buffer,
    input: Buffer,
    output: Buffer,
    readback: Buffer,
    bindings: wgpu::BindGroup,
}

impl Engine {
    fn new() -> Option<Self> {
        let instance = wgpu::Instance::new(&wgpu::InstanceDescriptor {
            backends: wgpu::Backends::METAL,
            ..Default::default()
        });
        let adapter = pollster::block_on(instance.request_adapter(&Default::default())).ok()?;
        let (device, queue) =
            pollster::block_on(adapter.request_device(&Default::default())).ok()?;
        let failed = Arc::new(AtomicBool::new(false));
        let error = failed.clone();
        device.on_uncaptured_error(Arc::new(move |_| error.store(true, Ordering::Release)));
        let lost = failed.clone();
        device.set_device_lost_callback(move |_, _| lost.store(true, Ordering::Release));
        let shader = device.create_shader_module(wgpu::include_wgsl!("detail.wgsl"));
        let pipeline = device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
            label: Some("LumaSway spatial detail"),
            layout: None,
            module: &shader,
            entry_point: Some("detail"),
            compilation_options: Default::default(),
            cache: None,
        });
        if failed.load(Ordering::Acquire) {
            return None;
        }
        let buffer = |size, usage| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: None,
                size,
                usage,
                mapped_at_creation: false,
            })
        };
        let bytes = (MAX_SAMPLES * size_of::<f32>()) as u64;
        let params = buffer(32, Usage::UNIFORM | Usage::COPY_DST);
        let input = buffer(bytes, Usage::STORAGE | Usage::COPY_DST);
        let output = buffer(bytes, Usage::STORAGE | Usage::COPY_SRC);
        let readback = buffer(bytes, Usage::MAP_READ | Usage::COPY_DST);
        let entries = [(0, &params), (1, &input), (2, &output)].map(|(binding, buffer)| {
            wgpu::BindGroupEntry {
                binding,
                resource: buffer.as_entire_binding(),
            }
        });
        let bindings = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: None,
            layout: &pipeline.get_bind_group_layout(0),
            entries: &entries,
        });
        Some(Self {
            device,
            queue,
            pipeline,
            failed,
            params,
            input,
            output,
            readback,
            bindings,
        })
    }

    fn tile(
        &self,
        spec: Detail,
        width: usize,
        top: usize,
        input: &[f32],
        pixels: &mut [[f32; 3]],
    ) -> Option<()> {
        if self.failed.load(Ordering::Acquire) {
            return None;
        }
        let w = width as u32;
        let rows = (pixels.len() / width) as u32;
        let params = [
            w,
            (input.len() / width) as u32,
            top as u32,
            rows,
            spec.edge.to_bits(),
            spec.fine.to_bits(),
            spec.clarity.to_bits(),
            spec.denoise as u32,
        ];
        self.queue
            .write_buffer(&self.params, 0, bytemuck::cast_slice(&params));
        self.queue
            .write_buffer(&self.input, 0, bytemuck::cast_slice(input));
        let bytes = (pixels.len() * size_of::<f32>()) as u64;
        let mut commands = self.device.create_command_encoder(&Default::default());
        {
            let mut pass = commands.begin_compute_pass(&Default::default());
            pass.set_pipeline(&self.pipeline);
            pass.set_bind_group(0, &self.bindings, &[]);
            pass.dispatch_workgroups(w.div_ceil(THREADS), rows.div_ceil(THREADS), 1);
        }
        commands.copy_buffer_to_buffer(&self.output, 0, &self.readback, 0, bytes);
        let submission = self.queue.submit([commands.finish()]);
        let slice = self.readback.slice(..bytes);
        let (tx, rx) = mpsc::sync_channel(1);
        slice.map_async(wgpu::MapMode::Read, move |status| {
            let _ = tx.send(status);
        });
        self.device
            .poll(wgpu::PollType::Wait {
                submission_index: Some(submission),
                timeout: Some(Duration::from_secs(5)),
            })
            .ok()?;
        rx.try_recv().ok()?.ok()?;
        if self.failed.load(Ordering::Acquire) {
            return None;
        }
        {
            let mapped = slice.get_mapped_range();
            let scales: &[f32] = bytemuck::cast_slice(&mapped);
            pixels
                .par_iter_mut()
                .zip(scales.par_iter())
                .enumerate()
                .for_each(|(i, (rgb, &scale))| {
                    // Metal may fuse additions around the edge threshold. Recheck
                    // only uncertain samples using the same CPU branch as fallback.
                    let scale = if scale < 0.0 {
                        spec.scale(
                            width,
                            input.len() / width,
                            input,
                            i % width,
                            top + i / width,
                        )
                    } else {
                        scale
                    };
                    for channel in rgb {
                        *channel *= scale;
                    }
                });
        }
        self.readback.unmap();
        Some(())
    }
}

pub(super) fn apply(
    spec: Detail,
    width: usize,
    lumas: &[f32],
    pixels: &mut [[f32; 3]],
    cancelled: &dyn Fn() -> bool,
) -> Result<usize, ImagingError> {
    static ENGINE: OnceLock<Option<Mutex<Engine>>> = OnceLock::new();
    let Some(engine) = ENGINE.get_or_init(|| Engine::new().map(Mutex::new)) else {
        return Ok(0);
    };
    let Ok(engine) = engine.try_lock() else {
        return Ok(0);
    };
    let max_dimension =
        engine.device.limits().max_compute_workgroups_per_dimension as usize * THREADS as usize;
    let tile_rows = (MAX_SAMPLES / width)
        .saturating_sub(2 * HALO)
        .min(max_dimension);
    if width > max_dimension || tile_rows == 0 {
        return Ok(0);
    }
    let height = pixels.len() / width;
    for y in (0..height).step_by(tile_rows) {
        check_cancelled(cancelled)?;
        let end = (y + tile_rows).min(height);
        let first = y.saturating_sub(HALO);
        let last = (end + HALO).min(height);
        let input = &lumas[first * width..last * width];
        if engine
            .tile(
                spec,
                width,
                y - first,
                input,
                &mut pixels[y * width..end * width],
            )
            .is_none()
        {
            engine.failed.store(true, Ordering::Release);
            return Ok(y);
        }
    }
    Ok(height)
}
