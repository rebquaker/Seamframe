// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

// Hide the console window in release builds.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod audio;
mod capture;
mod controller;
mod engine;
mod render;
mod settings;
mod updater;
mod video_window;

use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QString, QUrl};

fn main() {
    env_logger::Builder::from_env(env_logger::Env::default().default_filter_or("info,wgpu_core=warn,wgpu_hal=warn,naga=warn"))
        .init();

    // Dark Material look for the control panel (can be overridden from the environment).
    if std::env::var_os("QT_QUICK_CONTROLS_STYLE").is_none() {
        unsafe {
            std::env::set_var("QT_QUICK_CONTROLS_STYLE", "Material");
            std::env::set_var("QT_QUICK_CONTROLS_MATERIAL_THEME", "Dark");
            std::env::set_var("QT_QUICK_CONTROLS_MATERIAL_ACCENT", "#3DDC84");
        }
    }

    let mut app = QGuiApplication::new();
    if let Some(mut app) = app.as_mut() {
        app.as_mut().set_application_name(&QString::from("Seamframe"));
        app.as_mut().set_organization_name(&QString::from("Seamframe"));
    }
    let mut engine = QQmlApplicationEngine::new();
    if let Some(engine) = engine.as_mut() {
        engine.load(&QUrl::from("qrc:/qt/qml/Seamframe/qml/Main.qml"));
    }
    if let Some(app) = app.as_mut() {
        app.exec();
    }
    // Make sure the worker threads stop before the windows go away.
    if let Some(e) = engine::Engine::try_global() {
        e.shutdown();
    }
    std::process::exit(0);
}
