// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

use cxx_qt_build::{CxxQtBuilder, QmlModule};

fn main() {
    CxxQtBuilder::new_qml_module(QmlModule::new("Seamframe").qml_files([
        "qml/Main.qml",
        "qml/SettingsPanel.qml",
        "qml/Osd.qml",
        "qml/Section.qml",
        "qml/SliderRow.qml",
        "qml/ComboRow.qml",
        "qml/SwitchRow.qml",
    ]))
    .qt_module("Gui")
    .qt_module("Quick")
    .files(["src/controller.rs"])
    .build();

    for f in std::fs::read_dir("src/shaders").unwrap() {
        println!("cargo:rerun-if-changed={}", f.unwrap().path().display());
    }
}
