#![cfg_attr(target_family = "wasm", no_main)]

//! Liquid glass that follows the pointer over text, stripes and a lit cube,
//! and the system's accessibility display settings, which an app applies.

#[path = "example_support/fonts.rs"]
mod example_support;

use gpui::{
    App, Bounds, Context, Corners, GlassStyle, Mesh, MeshLighting, MeshVertex, MouseMoveEvent,
    Pixels, Point, Window, WindowBounds, WindowOptions, canvas, div, hsla, point, prelude::*, px,
    rgb, size,
};
use gpui_platform::application;
use std::sync::Arc;

const TEXT: &str = "Glass refracts, blurs and tints whatever was painted before it. \
    Move the pointer to carry it over the text, the stripes and the cube, and look \
    at the rim, where the backdrop bends, and at how the shadow deepens over detail.";

struct GlassExample {
    pointer: Point<Pixels>,
    turn: f32,
}

/// A cube turned by `turn` radians, to fill a square of `side` logical pixels.
fn cube(side: f32, turn: f32) -> Mesh {
    let (sin, cos) = turn.sin_cos();
    let (tilt_sin, tilt_cos) = 0.5_f32.sin_cos();
    let rotate = |[x, y, z]: [f32; 3]| {
        let (x, z) = (x * cos + z * sin, z * cos - x * sin);
        [x, y * tilt_cos - z * tilt_sin, y * tilt_sin + z * tilt_cos]
    };
    let mut mesh = Mesh::default();
    for axis in 0..3 {
        for direction in [-1., 1.] {
            let mut normal = [0.; 3];
            normal[axis] = direction;
            let color = rgb([0xe4572e, 0x17bebb, 0xffc914][axis]);
            let first = mesh.vertices.len() as u32;
            for (u, v) in [(-1., -1.), (1., -1.), (1., 1.), (-1., 1.)] {
                let mut corner = normal;
                corner[(axis + 1) % 3] = u;
                corner[(axis + 2) % 3] = v;
                let [x, y, z] = rotate(corner);
                mesh.vertices.push(MeshVertex::new(
                    side * (0.5 + x * 0.27),
                    side * (0.5 + y * 0.27),
                    0.5 - z * 0.25,
                    rotate(normal),
                    color,
                ));
            }
            mesh.indices
                .extend([0, 1, 2, 0, 2, 3].map(|corner| first + corner));
        }
    }
    mesh
}

impl Render for GlassExample {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let display = cx.accessibility_display();
        if !display.reduce_motion {
            self.turn += 0.01;
            window.request_animation_frame();
        }
        let turn = self.turn;
        let pane = size(px(260.), px(120.));
        let draws_glass = window.supports_effects() && !display.reduce_transparency;

        div()
            .size_full()
            .relative()
            .bg(gpui::white())
            .text_color(gpui::black())
            .on_mouse_move(cx.listener(|this, event: &MouseMoveEvent, _, cx| {
                this.pointer = event.position;
                cx.notify();
            }))
            .child(
                div()
                    .size_full()
                    .flex()
                    .flex_col()
                    .gap_4()
                    .p_4()
                    .child(TEXT)
                    .child(div().flex().children((0..16).map(|index| {
                        div()
                            .h(px(90.))
                            .flex_1()
                            .bg(hsla(index as f32 / 16., 0.8, 0.55, 1.))
                    })))
                    .child(
                        canvas(
                            |_, _, _| {},
                            move |bounds, _, window, _| {
                                let side = f32::from(bounds.size.height);
                                window.paint_mesh(
                                    Bounds::new(bounds.origin, size(px(side), px(side))),
                                    Corners::default(),
                                    Arc::new(cube(side, turn)),
                                    MeshLighting::default(),
                                );
                            },
                        )
                        .h(px(220.))
                        .w_full(),
                    )
                    .child(format!(
                        "Draws glass and meshes: {}. {display:?}",
                        window.supports_effects()
                    )),
            )
            .child(
                div()
                    .absolute()
                    .left(self.pointer.x - pane.width / 2.)
                    .top(self.pointer.y - pane.height / 2.)
                    .w(pane.width)
                    .h(pane.height)
                    .rounded(px(32.))
                    .flex()
                    .items_center()
                    .justify_center()
                    .map(|this| {
                        if draws_glass {
                            this.glass(GlassStyle::default())
                        } else {
                            this.bg(hsla(0., 0., 0.94, 1.)).border_1()
                        }
                    })
                    .child("Glass"),
            )
    }
}

fn run_example() {
    application().run(|cx: &mut App| {
        if !example_support::load_fonts(cx) {
            return;
        }
        let bounds = Bounds::centered(None, size(px(720.), px(560.)), cx);
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                ..Default::default()
            },
            |_, cx| {
                cx.new(|_| GlassExample {
                    pointer: point(px(300.), px(120.)),
                    turn: 0.6,
                })
            },
        )
        .detach_and_log_err(cx);
        cx.activate(true);
    });
}

#[cfg(not(target_family = "wasm"))]
fn main() {
    run_example();
}

#[cfg(target_family = "wasm")]
#[wasm_bindgen::prelude::wasm_bindgen(start)]
pub fn start() {
    gpui_platform::web_init();
    run_example();
}
