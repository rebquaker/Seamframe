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
    let builder = CxxQtBuilder::new_qml_module(module);
    // qmlcachegen emits the QML strings (accents included) as UTF-8 literals in C++.
    // MSVC reads sources in the ANSI code page unless told otherwise, which garbles them.
    // SAFETY: only adds a compiler flag.
    let builder = unsafe {
        builder.cc_builder(|cc| {
            cc.flag_if_supported("/utf-8");
        })
    };
    builder
    .qt_module("Gui")
    .qt_module("Quick")
    .files(["src/controller.rs"])
    .build();

    for f in std::fs::read_dir("src/shaders").unwrap() {
        println!("cargo:rerun-if-changed={}", f.unwrap().path().display());
    }
}
