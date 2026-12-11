// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

use cxx_qt_build::{CxxQtBuilder, QmlFile, QmlModule};

fn main() {
    let module = QmlModule::new("Seamframe")
        .qml_file(QmlFile::from("qml/Theme.qml").singleton(true))
        .qml_file(QmlFile::from("qml/I18n.qml").singleton(true))
        .qml_files([
            "qml/Main.qml",
            "qml/SettingsPanel.qml",
            "qml/Osd.qml",
            "qml/Toast.qml",
            "qml/NoSignal.qml",
            "qml/CompareBadge.qml",
            "qml/Card.qml",
            "qml/NavButton.qml",
            "qml/PresetButton.qml",
            "qml/SliderRow.qml",
            "qml/ComboRow.qml",
            "qml/SwitchRow.qml",
        ]);
    CxxQtBuilder::new_qml_module(module)
    .qt_module("Gui")
    .qt_module("Quick")
    .files(["src/controller.rs"])
    .build();

    for f in std::fs::read_dir("src/shaders").unwrap() {
        println!("cargo:rerun-if-changed={}", f.unwrap().path().display());
    }
}
