// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

//! Native child window that hosts the wgpu swapchain inside the QML main window.
//! It is transparent to mouse hit-testing, so clicks / keys stay with the QML window.

use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, RECT, WPARAM};
use windows::Win32::Graphics::Gdi::{BLACK_BRUSH, GetStockObject, HBRUSH};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Threading::GetCurrentProcessId;
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::{BOOL, PCWSTR, w};

const CLASS_NAME: PCWSTR = w!("SeamframeVideoSurface");

unsafe extern "system" fn wndproc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
    match msg {
        // Let the parent (QML) window receive mouse input.
        WM_NCHITTEST => LRESULT(HTTRANSPARENT as isize),
        WM_ERASEBKGND => LRESULT(1),
        _ => unsafe { DefWindowProcW(hwnd, msg, wp, lp) },
    }
}

struct FindCtx {
    pid: u32,
    title: Vec<u16>,
    found: HWND,
    area: i64,
}

unsafe extern "system" fn enum_proc(hwnd: HWND, lp: LPARAM) -> BOOL {
    let ctx = unsafe { &mut *(lp.0 as *mut FindCtx) };
    let mut pid = 0u32;
    unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
    if pid != ctx.pid {
        return BOOL(1);
    }
    // Skip tool windows (OSD / settings panel): Qt gives untitled windows the app name,
    // so several windows of this process can share the main window's title.
    let ex = unsafe { GetWindowLongPtrW(hwnd, GWL_EXSTYLE) } as u32;
    if ex & WS_EX_TOOLWINDOW.0 != 0 {
        return BOOL(1);
    }
    let mut buf = [0u16; 256];
    let n = unsafe { GetWindowTextW(hwnd, &mut buf) } as usize;
    if buf[..n] == ctx.title[..] {
        // Keep the largest match.
        let mut rc = RECT::default();
        unsafe {
            let _ = GetClientRect(hwnd, &mut rc);
        }
        let area = (rc.right - rc.left) as i64 * (rc.bottom - rc.top) as i64;
        if ctx.found.0.is_null() || area > ctx.area {
            ctx.found = hwnd;
            ctx.area = area;
        }
    }
    BOOL(1)
}

/// Finds a top-level window of this process by its exact title.
pub fn find_window_by_title(title: &str) -> Option<HWND> {
    let mut ctx = FindCtx {
        pid: unsafe { GetCurrentProcessId() },
        title: title.encode_utf16().collect(),
        found: HWND::default(),
        area: 0,
    };
    unsafe {
        let _ = EnumWindows(Some(enum_proc), LPARAM(&mut ctx as *mut _ as isize));
    }
    if ctx.found.0.is_null() { None } else { Some(ctx.found) }
}

/// Creates the child window covering the parent's client area. Must run on the GUI thread.
pub fn create_child(parent: HWND) -> Option<HWND> {
    unsafe {
        let hinst = GetModuleHandleW(None).ok()?;
        let wc = WNDCLASSW {
            style: CS_HREDRAW | CS_VREDRAW,
            lpfnWndProc: Some(wndproc),
            hInstance: hinst.into(),
            lpszClassName: CLASS_NAME,
            hbrBackground: HBRUSH(GetStockObject(BLACK_BRUSH).0),
            hCursor: HCURSOR::default(),
            ..Default::default()
        };
        // Ignore "already registered".
        RegisterClassW(&wc);
        let mut rc = RECT::default();
        let _ = GetClientRect(parent, &mut rc);
        let hwnd = CreateWindowExW(
            WS_EX_NOPARENTNOTIFY | WS_EX_TRANSPARENT,
            CLASS_NAME,
            w!("video"),
            WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS | WS_DISABLED,
            0,
            0,
            (rc.right - rc.left).max(1),
            (rc.bottom - rc.top).max(1),
            Some(parent),
            None,
            Some(hinst.into()),
            None,
        )
        .ok()?;
        Some(hwnd)
    }
}

/// Resize the child to fill the parent's client area. GUI thread only.
pub fn fit_child_to_parent(child: HWND) {
    unsafe {
        let Ok(parent) = GetParent(child) else { return };
        let mut rc = RECT::default();
        if GetClientRect(parent, &mut rc).is_ok() {
            let _ = SetWindowPos(
                child,
                None,
                0,
                0,
                (rc.right - rc.left).max(1),
                (rc.bottom - rc.top).max(1),
                SWP_NOZORDER | SWP_NOACTIVATE,
            );
        }
    }
}

/// Client size of a window (safe from any thread: no messages are sent).
pub fn client_size(hwnd: isize) -> (u32, u32) {
    let mut rc = RECT::default();
    unsafe {
        let _ = GetClientRect(HWND(hwnd as *mut _), &mut rc);
    }
    ((rc.right - rc.left).max(1) as u32, (rc.bottom - rc.top).max(1) as u32)
}
