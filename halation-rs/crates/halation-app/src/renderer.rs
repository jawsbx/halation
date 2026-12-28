use crate::tail;
use bytemuck::{Pod, Zeroable};
use halation_core::LightLook;
use image::RgbaImage;
use std::sync::Arc;
use winit::raw_window_handle::{HasRawDisplayHandle, HasRawWindowHandle};
use winit::window::Window;

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct Look {
    size: [f32; 2],
    head: f32,
    reach: f32,
    trail: f32,
    still: f32,
    beat: f32,
    strength: f32,
    spill: f32,
    boost: f32,
    pad: [f32; 2],
    color: [f32; 4],
    inset: f32,
    corner: f32,
    top_corner: f32,
    pixel: f32,
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct RoomUniform {
    size: [f32; 2],
    place: [f32; 2],
    drift: [f32; 2],
    rub_back: [f32; 2],
    rub_front: [f32; 2],
    grain: [f32; 2],
    cut: f32,
    full: f32,
    pan: f32,
    scene: f32,
    shown: f32,
    art: f32,
    rest: f32,
    cut_alpha: f32,
    has_cut: f32,
    label: f32,
    pad: [f32; 2],
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct BaseUniform {
    size: [f32; 2],
    corner: [f32; 2],
    side: f32,
    weight: f32,
    pad: [f32; 2],
}

pub struct Gpu {
    surface: wgpu::Surface<'static>,
    device: wgpu::Device,
    queue: wgpu::Queue,
    config: wgpu::SurfaceConfiguration,
    room_pipeline: wgpu::RenderPipeline,
    light_pipeline: wgpu::RenderPipeline,
    layer_pipeline: wgpu::RenderPipeline,
    blur_pipeline: wgpu::RenderPipeline,
    sampler: wgpu::Sampler,
    tile: wgpu::Sampler,
    look: wgpu::Buffer,
    table: wgpu::Buffer,
    soft_table: wgpu::Buffer,
    room: wgpu::Buffer,
    base: wgpu::Buffer,
    picture: wgpu::Texture,
    soft: wgpu::Texture,
    fibre: wgpu::Texture,
    grain: wgpu::Texture,
    overlay: wgpu::Texture,
    dummy: wgpu::Texture,
    spill: SoftPass,
    bleed: SoftPass,
    room_layout: wgpu::BindGroupLayout,
    light_layout: wgpu::BindGroupLayout,
}

struct SoftPass {
    drawn: wgpu::Texture,
    spare: wgpu::Texture,
    unit: f32,
    blur: f32,
    layer_widths: wgpu::Buffer,
    blur_across: wgpu::Buffer,
    blur_down: wgpu::Buffer,
}

impl Gpu {
    pub async fn new(window: Arc<Window>) -> Self {
        let size = window.inner_size();
        let instance = wgpu::Instance::new(wgpu::InstanceDescriptor {
            backends: wgpu::Backends::all(),
            ..Default::default()
        });
        let surface = unsafe {
            instance
                .create_surface_unsafe(wgpu::SurfaceTargetUnsafe::RawHandle {
                    raw_display_handle: window.raw_display_handle().expect("display"),
                    raw_window_handle: window.raw_window_handle().expect("window"),
                })
                .expect("surface")
        };
        let adapter = instance
            .request_adapter(&wgpu::RequestAdapterOptions {
                compatible_surface: Some(&surface),
                power_preference: wgpu::PowerPreference::HighPerformance,
                force_fallback_adapter: false,
            })
            .await
            .expect("graphics adapter");
        let (device, queue) = adapter
            .request_device(&wgpu::DeviceDescriptor::default(), None)
            .await
            .expect("graphics device");
        let caps = surface.get_capabilities(&adapter);
        let format = caps
            .formats
            .iter()
            .copied()
            .find(|format| format.is_srgb())
            .unwrap_or(caps.formats[0]);
        let config = wgpu::SurfaceConfiguration {
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            format,
            width: size.width.max(1),
            height: size.height.max(1),
            present_mode: wgpu::PresentMode::Fifo,
            alpha_mode: caps.alpha_modes[0],
            view_formats: vec![],
            desired_maximum_frame_latency: 2,
        };
        surface.configure(&device, &config);

        let light_shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("light"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/light.wgsl").into()),
        });
        let room_shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("room"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/room.wgsl").into()),
        });
        let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            address_mode_u: wgpu::AddressMode::ClampToEdge,
            address_mode_v: wgpu::AddressMode::ClampToEdge,
            ..Default::default()
        });
        let tile = device.create_sampler(&wgpu::SamplerDescriptor {
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            address_mode_u: wgpu::AddressMode::Repeat,
            address_mode_v: wgpu::AddressMode::Repeat,
            ..Default::default()
        });
        let look = uniform(&device, "look", std::mem::size_of::<Look>());
        let table = uniform(&device, "table", 16 * 16);
        let soft_table = uniform(&device, "soft table", 16 * 16);
        let room = uniform(&device, "room", std::mem::size_of::<RoomUniform>());
        let base = uniform(&device, "base", std::mem::size_of::<BaseUniform>());
        let picture = empty_texture(&device, 4, 4, "picture");
        let soft = empty_texture(&device, 4, 4, "soft");
        let fibre = empty_texture(&device, 4, 4, "fibre");
        let grain = empty_texture(&device, 4, 4, "grain");
        let overlay = empty_texture(&device, config.width, config.height, "overlay");
        let dummy = empty_texture(&device, 4, 4, "dummy");
        let aspect = config.width as f32 / config.height.max(1) as f32;
        let spill = SoftPass::new(&device, aspect, 4.0, 34.0, "spill");
        let bleed = SoftPass::new(&device, aspect, 2.0, 7.0, "bleed");

        let light_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("light"),
            entries: &[
                uniform_entry(0),
                uniform_entry(1),
                uniform_entry(2),
                texture_entry(3),
                texture_entry(4),
                sampler_entry(5),
            ],
        });
        let room_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("room"),
            entries: &[
                uniform_entry(0),
                uniform_entry(1),
                sampler_entry(2),
                texture_entry(3),
                texture_entry(4),
                texture_entry(5),
                texture_entry(6),
                texture_entry(7),
                sampler_entry(8),
            ],
        });
        let light_pipeline = pipeline(&device, &light_layout, &light_shader, "cover", "light", format, true);
        let layer_pipeline = pipeline_r(&device, &light_layout, &light_shader, "layer");
        let blur_pipeline = pipeline_r(&device, &light_layout, &light_shader, "blur");
        let room_pipeline = pipeline(&device, &room_layout, &room_shader, "fill", "room_pass", format, false);

        let packed = tail::packed(&tail::core());
        queue.write_buffer(&table, 0, bytemuck::cast_slice(&packed));
        let soft_packed = tail::packed(&tail::soft());
        queue.write_buffer(&soft_table, 0, bytemuck::cast_slice(&soft_packed));

        Self {
            surface,
            device,
            queue,
            config,
            room_pipeline,
            light_pipeline,
            layer_pipeline,
            blur_pipeline,
            sampler,
            tile,
            look,
            table,
            soft_table,
            room,
            base,
            picture,
            soft,
            fibre,
            grain,
            overlay,
            dummy,
            spill,
            bleed,
            room_layout,
            light_layout,
        }
    }

    pub fn resize(&mut self, width: u32, height: u32) {
        if width == 0 || height == 0 {
            return;
        }
        self.config.width = width;
        self.config.height = height;
        self.surface.configure(&self.device, &self.config);
        self.overlay = empty_texture(&self.device, width, height, "overlay");
        let aspect = width as f32 / height as f32;
        self.spill.resize(&self.device, aspect);
        self.bleed.resize(&self.device, aspect);
    }

    pub fn upload_art(&mut self, picture: &RgbaImage, soft: &RgbaImage, fibre: &RgbaImage, grain: &RgbaImage) {
        self.picture = texture_from(&self.device, &self.queue, picture, "picture");
        self.soft = texture_from(&self.device, &self.queue, soft, "soft");
        self.fibre = texture_from(&self.device, &self.queue, fibre, "fibre");
        self.grain = texture_from(&self.device, &self.queue, grain, "grain");
    }

    pub fn draw(&mut self, look: LightLook, scene: f32, rest: f32, overlay: &RgbaImage) {
        write_texture(&self.queue, &self.overlay, overlay);
        let aspect = self.config.width as f32 / self.config.height.max(1) as f32;
        let look_u = Look {
            size: [720.0 * aspect, 720.0],
            head: look.head,
            reach: look.reach,
            trail: look.trail,
            still: if look.is_still { 1.0 } else { 0.0 },
            beat: look.beat,
            strength: look.strength,
            spill: look.spill,
            boost: 1.0,
            pad: [0.0; 2],
            color: [look.color.red, look.color.green, look.color.blue, 1.0],
            inset: 5.0,
            corner: 10.0,
            top_corner: 10.0,
            pixel: 720.0 / self.config.height.max(1) as f32,
        };
        self.queue.write_buffer(&self.look, 0, bytemuck::bytes_of(&look_u));
        let layout = halation_core::RoomLayout::new(self.config.width as f64, self.config.height as f64);
        let room = RoomUniform {
            size: [layout.width as f32, layout.height as f32],
            place: [0.0; 2],
            drift: [0.0; 2],
            rub_back: [0.0; 2],
            rub_front: [0.0; 2],
            grain: [0.0; 2],
            cut: 1.0,
            full: 1.0,
            pan: 0.0,
            scene,
            shown: 1.0,
            art: 1.0,
            rest,
            cut_alpha: 0.0,
            has_cut: 0.0,
            label: 0.0,
            pad: [0.0; 2],
        };
        self.queue.write_buffer(&self.room, 0, bytemuck::bytes_of(&room));
        let base = BaseUniform {
            size: [1280.0, 720.0],
            corner: [0.0; 2],
            side: 720.0,
            weight: 1.0,
            pad: [0.0; 2],
        };
        self.queue.write_buffer(&self.base, 0, bytemuck::bytes_of(&base));

        let frame = match self.surface.get_current_texture() {
            Ok(frame) => frame,
            Err(_) => {
                self.surface.configure(&self.device, &self.config);
                return;
            }
        };
        let frame_view = frame.texture.create_view(&wgpu::TextureViewDescriptor::default());
        let mut encoder = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: None });

        self.soften(&mut encoder, true, [60.0 + 50.0 * look.beat, 46.0, 0.30, 4.0]);
        self.soften(&mut encoder, false, [14.0 + 10.0 * look.beat, 10.0, 0.38, 2.0]);

        let soft = view(&self.soft);
        let picture = view(&self.picture);
        let fibre = view(&self.fibre);
        let grain = view(&self.grain);
        let overlay = view(&self.overlay);
        let room_bind = self.device.create_bind_group(&wgpu::BindGroupDescriptor {
            layout: &self.room_layout,
            entries: &[
                bind_buf(0, &self.room),
                bind_buf(1, &self.base),
                bind_samp(2, &self.sampler),
                bind_view(3, &soft),
                bind_view(4, &picture),
                bind_view(5, &fibre),
                bind_view(6, &grain),
                bind_view(7, &overlay),
                bind_samp(8, &self.tile),
            ],
            label: None,
        });
        {
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("room"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &frame_view,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::BLACK),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
            });
            pass.set_pipeline(&self.room_pipeline);
            pass.set_bind_group(0, &room_bind, &[]);
            pass.draw(0..3, 0..1);
        }
        let light_bind = self.light_bind(&self.table, &self.spill.layer_widths, &self.spill.drawn, &self.bleed.drawn);
        {
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("light"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &frame_view,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Load,
                        store: wgpu::StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
            });
            pass.set_pipeline(&self.light_pipeline);
            pass.set_bind_group(0, &light_bind, &[]);
            pass.draw(0..3, 0..1);
        }
        self.queue.submit(Some(encoder.finish()));
        frame.present();
    }

    fn soften(&self, encoder: &mut wgpu::CommandEncoder, spill: bool, widths: [f32; 4]) {
        let soft = if spill { &self.spill } else { &self.bleed };
        self.queue.write_buffer(&soft.layer_widths, 0, bytemuck::cast_slice(&widths));
        let across = [1.0 / soft.drawn.width().max(1) as f32, 0.0, soft.blur / soft.unit, 0.0];
        let down = [0.0, 1.0 / soft.drawn.height().max(1) as f32, soft.blur / soft.unit, 0.0];
        self.queue.write_buffer(&soft.blur_across, 0, bytemuck::cast_slice(&across));
        self.queue.write_buffer(&soft.blur_down, 0, bytemuck::cast_slice(&down));
        self.pass_soft(encoder, &soft.drawn, &self.layer_pipeline, &self.soft_table, &soft.layer_widths, &self.dummy, &self.dummy);
        self.pass_soft(encoder, &soft.spare, &self.blur_pipeline, &self.soft_table, &soft.blur_across, &soft.drawn, &self.dummy);
        self.pass_soft(encoder, &soft.drawn, &self.blur_pipeline, &self.soft_table, &soft.blur_down, &soft.spare, &self.dummy);
    }

    fn pass_soft(
        &self,
        encoder: &mut wgpu::CommandEncoder,
        target: &wgpu::Texture,
        pipeline: &wgpu::RenderPipeline,
        table: &wgpu::Buffer,
        widths: &wgpu::Buffer,
        spill: &wgpu::Texture,
        bleed: &wgpu::Texture,
    ) {
        let view = target.create_view(&wgpu::TextureViewDescriptor::default());
        let bind = self.light_bind(table, widths, spill, bleed);
        let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("soft"),
            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                view: &view,
                resolve_target: None,
                ops: wgpu::Operations {
                    load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
                    store: wgpu::StoreOp::Store,
                },
            })],
            depth_stencil_attachment: None,
            timestamp_writes: None,
            occlusion_query_set: None,
        });
        pass.set_pipeline(pipeline);
        pass.set_bind_group(0, &bind, &[]);
        pass.draw(0..3, 0..1);
    }

    fn light_bind(&self, table: &wgpu::Buffer, widths: &wgpu::Buffer, spill: &wgpu::Texture, bleed: &wgpu::Texture) -> wgpu::BindGroup {
        let spill = view(spill);
        let bleed = view(bleed);
        self.device.create_bind_group(&wgpu::BindGroupDescriptor {
            layout: &self.light_layout,
            entries: &[
                bind_buf(0, &self.look),
                bind_buf(1, table),
                bind_buf(2, widths),
                bind_view(3, &spill),
                bind_view(4, &bleed),
                bind_samp(5, &self.sampler),
            ],
            label: None,
        })
    }
}

impl SoftPass {
    fn new(device: &wgpu::Device, aspect: f32, unit: f32, blur: f32, label: &str) -> Self {
        let (width, height) = soft_size(aspect, unit);
        Self {
            drawn: empty_texture(device, width, height, label),
            spare: empty_texture(device, width, height, label),
            unit,
            blur,
            layer_widths: uniform(device, "layer widths", 16),
            blur_across: uniform(device, "blur across", 16),
            blur_down: uniform(device, "blur down", 16),
        }
    }

    fn resize(&mut self, device: &wgpu::Device, aspect: f32) {
        let (width, height) = soft_size(aspect, self.unit);
        self.drawn = empty_texture(device, width, height, "soft");
        self.spare = empty_texture(device, width, height, "soft");
    }
}

fn soft_size(aspect: f32, unit: f32) -> (u32, u32) {
    (((720.0 * aspect / unit).round() as u32).max(1), ((720.0 / unit).round() as u32).max(1))
}

fn uniform(device: &wgpu::Device, label: &str, size: usize) -> wgpu::Buffer {
    device.create_buffer(&wgpu::BufferDescriptor {
        label: Some(label),
        size: size as u64,
        usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
        mapped_at_creation: false,
    })
}

fn empty_texture(device: &wgpu::Device, width: u32, height: u32, label: &str) -> wgpu::Texture {
    device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: wgpu::Extent3d { width: width.max(1), height: height.max(1), depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST | wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
    })
}

fn texture_from(device: &wgpu::Device, queue: &wgpu::Queue, image: &RgbaImage, label: &str) -> wgpu::Texture {
    let texture = empty_texture(device, image.width(), image.height(), label);
    write_texture(queue, &texture, image);
    texture
}

fn write_texture(queue: &wgpu::Queue, texture: &wgpu::Texture, image: &RgbaImage) {
    queue.write_texture(
        wgpu::ImageCopyTexture {
            texture,
            mip_level: 0,
            origin: wgpu::Origin3d::ZERO,
            aspect: wgpu::TextureAspect::All,
        },
        image.as_raw(),
        wgpu::ImageDataLayout {
            offset: 0,
            bytes_per_row: Some(4 * image.width()),
            rows_per_image: Some(image.height()),
        },
        wgpu::Extent3d {
            width: image.width(),
            height: image.height(),
            depth_or_array_layers: 1,
        },
    );
}

fn pipeline(
    device: &wgpu::Device,
    layout: &wgpu::BindGroupLayout,
    shader: &wgpu::ShaderModule,
    vertex: &str,
    fragment: &str,
    format: wgpu::TextureFormat,
    blend: bool,
) -> wgpu::RenderPipeline {
    let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
        bind_group_layouts: &[layout],
        push_constant_ranges: &[],
        label: None,
    });
    device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
        label: Some(fragment),
        layout: Some(&pipeline_layout),
        vertex: wgpu::VertexState { module: shader, entry_point: vertex, buffers: &[] },
        fragment: Some(wgpu::FragmentState {
            module: shader,
            entry_point: fragment,
            targets: &[Some(wgpu::ColorTargetState {
                format,
                blend: if blend { Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING) } else { Some(wgpu::BlendState::REPLACE) },
                write_mask: wgpu::ColorWrites::ALL,
            })],
        }),
        primitive: wgpu::PrimitiveState::default(),
        depth_stencil: None,
        multisample: wgpu::MultisampleState::default(),
        multiview: None,
    })
}

fn pipeline_r(device: &wgpu::Device, layout: &wgpu::BindGroupLayout, shader: &wgpu::ShaderModule, fragment: &str) -> wgpu::RenderPipeline {
    pipeline(device, layout, shader, "cover", fragment, wgpu::TextureFormat::Rgba8Unorm, false)
}

fn uniform_entry(binding: u32) -> wgpu::BindGroupLayoutEntry {
    wgpu::BindGroupLayoutEntry {
        binding,
        visibility: wgpu::ShaderStages::FRAGMENT | wgpu::ShaderStages::VERTEX,
        ty: wgpu::BindingType::Buffer {
            ty: wgpu::BufferBindingType::Uniform,
            has_dynamic_offset: false,
            min_binding_size: None,
        },
        count: None,
    }
}
fn texture_entry(binding: u32) -> wgpu::BindGroupLayoutEntry {
    wgpu::BindGroupLayoutEntry {
        binding,
        visibility: wgpu::ShaderStages::FRAGMENT,
        ty: wgpu::BindingType::Texture {
            sample_type: wgpu::TextureSampleType::Float { filterable: true },
            view_dimension: wgpu::TextureViewDimension::D2,
            multisampled: false,
        },
        count: None,
    }
}
fn sampler_entry(binding: u32) -> wgpu::BindGroupLayoutEntry {
    wgpu::BindGroupLayoutEntry {
        binding,
        visibility: wgpu::ShaderStages::FRAGMENT,
        ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
        count: None,
    }
}
fn bind_buf(binding: u32, buffer: &wgpu::Buffer) -> wgpu::BindGroupEntry<'_> {
    wgpu::BindGroupEntry { binding, resource: buffer.as_entire_binding() }
}
fn view(texture: &wgpu::Texture) -> wgpu::TextureView {
    texture.create_view(&wgpu::TextureViewDescriptor::default())
}
fn bind_view(binding: u32, view: &wgpu::TextureView) -> wgpu::BindGroupEntry<'_> {
    wgpu::BindGroupEntry {
        binding,
        resource: wgpu::BindingResource::TextureView(view),
    }
}
fn bind_samp(binding: u32, sampler: &wgpu::Sampler) -> wgpu::BindGroupEntry<'_> {
    wgpu::BindGroupEntry { binding, resource: wgpu::BindingResource::Sampler(sampler) }
}
