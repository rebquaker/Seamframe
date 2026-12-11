// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

//! QObject exposed to QML. Settings, device lists and stats are exchanged as JSON strings,
//! which keeps the bridge small and lets the QML panel bind to plain JS objects.

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    #[auto_cxx_name]
    unsafe extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qproperty(QString, settings_json)]
        #[qproperty(QString, stats_json)]
        #[qproperty(QString, devices_json)]
        #[qproperty(QString, status_text)]
        #[qproperty(QString, app_version)]
        #[qproperty(QString, update_json)]
        type AppController = super::AppControllerRust;

        /// Finds the QML window by title, embeds the native video surface and starts the engine.
        #[qinvokable]
        fn attach_video(self: Pin<&mut Self>, window_title: &QString) -> bool;

        /// Keeps the native video surface the size of the window.
        #[qinvokable]
        fn resize_video(self: Pin<&mut Self>);

        #[qinvokable]
        fn refresh_devices(self: Pin<&mut Self>);

        /// key = settings field, value_json = JSON encoded value (e.g. "1.5", "true", "\"name\"").
        #[qinvokable]
        fn set_setting(self: Pin<&mut Self>, key: &QString, value_json: &QString);

        #[qinvokable]
        fn reset_settings(self: Pin<&mut Self>);

        #[qinvokable]
        fn shutdown(self: Pin<&mut Self>);

        /// Asks GitHub for the latest release; the result arrives in updateJson.
        #[qinvokable]
        fn check_updates(self: Pin<&mut Self>);

        /// Downloads and stages the update. When updateJson.state becomes "restarting"
        /// the QML side closes the app and the new version starts by itself.
        #[qinvokable]
        fn install_update(self: Pin<&mut Self>);
    }

    impl cxx_qt::Threading for AppController {}
}

use crate::engine::Engine;
use crate::settings::Settings;
use core::pin::Pin;
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use std::time::Duration;

pub struct AppControllerRust {
    settings_json: QString,
    stats_json: QString,
    devices_json: QString,
    status_text: QString,
    app_version: QString,
    update_json: QString,
    video_hwnd: isize,
    stats_thread: bool,
}

impl Default for AppControllerRust {
    fn default() -> Self {
        let engine = Engine::global();
        let settings = serde_json::to_string(&engine.shared.settings()).unwrap_or_default();
        Self {
            settings_json: QString::from(settings.as_str()),
            stats_json: QString::from("{}"),
            devices_json: QString::from("{}"),
            status_text: QString::from("starting"),
            app_version: QString::from(crate::updater::VERSION),
            update_json: QString::from(update_json(&crate::updater::snapshot()).as_str()),
            video_hwnd: 0,
            stats_thread: false,
        }
    }
}

fn update_json(s: &crate::updater::UpdateState) -> String {
    serde_json::to_string(s).unwrap_or_else(|_| "{}".into())
}

fn devices_json() -> String {
    let d = Engine::global().shared.devices.lock().clone();
    serde_json::to_string(&d).unwrap_or_else(|_| "{}".into())
}

impl qobject::AppController {
    fn attach_video(mut self: Pin<&mut Self>, window_title: &QString) -> bool {
        if self.rust().video_hwnd != 0 {
            return true;
        }
        let title = window_title.to_string();
        let Some(parent) = crate::video_window::find_window_by_title(&title) else {
            return false;
        };
        let Some(child) = crate::video_window::create_child(parent) else {
            self.as_mut().set_status_text(QString::from("surface_failed"));
            return false;
        };
        let hwnd = child.0 as isize;
        self.as_mut().rust_mut().video_hwnd = hwnd;
        let engine = Engine::global();
        engine.start(hwnd);
        let dj = devices_json();
        self.as_mut().set_devices_json(QString::from(dj.as_str()));
        self.as_mut().start_stats_thread();
        true
    }

    fn start_stats_thread(mut self: Pin<&mut Self>) {
        if self.rust().stats_thread {
            return;
        }
        self.as_mut().rust_mut().stats_thread = true;
        let qt_thread = self.qt_thread();
        std::thread::Builder::new()
            .name("stats".into())
            .spawn(move || {
                let shared = Engine::global().shared.clone();
                let mut last_formats = 0usize;
                while !shared.is_shutdown() {
                    std::thread::sleep(Duration::from_millis(250));
                    let stats = serde_json::to_string(&*shared.stats.lock()).unwrap_or_default();
                    let status = shared.status.lock().clone();
                    let nformats = shared.devices.lock().formats.len();
                    let devs = if nformats != last_formats {
                        last_formats = nformats;
                        Some(devices_json())
                    } else {
                        None
                    };
                    let r = qt_thread.queue(move |mut obj| {
                        obj.as_mut().set_stats_json(QString::from(stats.as_str()));
                        if obj.status_text().to_string() != status {
                            obj.as_mut().set_status_text(QString::from(status.as_str()));
                        }
                        if let Some(d) = devs {
                            obj.as_mut().set_devices_json(QString::from(d.as_str()));
                        }
                    });
                    if r.is_err() {
                        break;
                    }
                }
            })
            .ok();
    }

    fn resize_video(self: Pin<&mut Self>) {
        let h = self.rust().video_hwnd;
        if h != 0 {
            crate::video_window::fit_child_to_parent(windows::Win32::Foundation::HWND(h as *mut _));
        }
    }

    fn refresh_devices(mut self: Pin<&mut Self>) {
        let engine = Engine::global();
        engine.refresh_devices();
        let dj = devices_json();
        self.as_mut().set_devices_json(QString::from(dj.as_str()));
    }

    fn set_setting(mut self: Pin<&mut Self>, key: &QString, value_json: &QString) {
        let engine = Engine::global();
        let key = key.to_string();
        let value: serde_json::Value = match serde_json::from_str(&value_json.to_string()) {
            Ok(v) => v,
            Err(e) => {
                log::warn!("invalid value for {key}: {e}");
                return;
            }
        };
        let cur = engine.shared.settings();
        let result = if key == "*" {
            // Several fields at once: {"key": value, ...}
            match value {
                serde_json::Value::Object(map) => map
                    .into_iter()
                    .try_fold(cur, |acc, (k, v)| acc.with_value(&k, v)),
                _ => Err("'*' expects an object".to_string()),
            }
        } else {
            cur.with_value(&key, value)
        };
        match result {
            Ok(new) => {
                engine.apply_settings(new.clone());
                let js = serde_json::to_string(&new).unwrap_or_default();
                self.as_mut().set_settings_json(QString::from(js.as_str()));
            }
            Err(e) => log::warn!("{e}"),
        }
    }

    fn reset_settings(mut self: Pin<&mut Self>) {
        let engine = Engine::global();
        let mut d = Settings::default();
        d.sanitize();
        engine.apply_settings(d.clone());
        let js = serde_json::to_string(&d).unwrap_or_default();
        self.as_mut().set_settings_json(QString::from(js.as_str()));
    }

    fn shutdown(self: Pin<&mut Self>) {
        Engine::global().shutdown();
    }

    fn update_reporter(self: Pin<&mut Self>) -> crate::updater::Reporter {
        let qt_thread = self.qt_thread();
        std::sync::Arc::new(move |s: &crate::updater::UpdateState| {
            let js = update_json(s);
            let _ = qt_thread.queue(move |mut obj| {
                obj.as_mut().set_update_json(QString::from(js.as_str()));
            });
        })
    }

    fn check_updates(self: Pin<&mut Self>) {
        crate::updater::check(self.update_reporter());
    }

    fn install_update(self: Pin<&mut Self>) {
        crate::updater::install(self.update_reporter());
    }
}
