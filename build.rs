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
            "qml/BlankInput.qml",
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
        // served at qrc:/qt/qml/Seamframe/assets/...
        .qrc_resources(["assets/seamframe-256.png", "assets/seamframe-mark-512.png"])
        .build();

    for f in std::fs::read_dir("src/shaders").unwrap() {
        println!("cargo:rerun-if-changed={}", f.unwrap().path().display());
    }

    // Icon for the .exe, the taskbar and the title bar. Qt's Windows platform plugin loads the
    // resource named IDI_ICON1 as the default window icon.
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        println!("cargo:rerun-if-changed=assets/seamframe.ico");
        let mut res = winresource::WindowsResource::new();
        res.set_icon_with_id("assets/seamframe.ico", "IDI_ICON1")
            .set("ProductName", "Seamframe")
            .set("FileDescription", "Seamframe");
        res.compile().expect("failed to compile Windows resources");
    }
}
