// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Win32k / User32 / GDI32 / IMM32 / UxTheme / DWM /
// Print Spooler core engine (win_core.zig).
// Portable across x86_64-windows, i386-windows, aarch64-windows, and host zig test
// with zero OS syscalls, zero libc dependencies, and zero 64-bit atomics.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;
pub const dllTrue = abi.dllTrue;
pub const dllFalse = abi.dllFalse;

pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_HANDLE: i32 = abi.E_HANDLE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_PROP_ID_UNSUPPORTED: i32 = @bitCast(@as(u32, 0x80070490));

// ============================================================================
// 1. 32-bit Atomic SpinLock (i386-windows-gnu safe)
// ============================================================================

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

var g_lock: SpinLock = .{};

// ============================================================================
// 2. Win32 ABI Types & Constants
// ============================================================================

pub const WNDPROC = *const fn (usize, u32, usize, isize) callconv(win_cc) isize;
pub const WNDENUMPROC = *const fn (usize, isize) callconv(win_cc) i32;
pub const MONITORENUMPROC = *const fn (usize, usize, ?*const RECT, isize) callconv(win_cc) i32;
pub const TIMERPROC = *const fn (usize, u32, usize, u32) callconv(win_cc) void;

pub const POINT = extern struct {
    x: i32 = 0,
    y: i32 = 0,
};

pub const SIZE = extern struct {
    cx: i32 = 0,
    cy: i32 = 0,
};

pub const RECT = extern struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,

    pub fn contains(self: RECT, x: i32, y: i32) bool {
        return x >= self.left and x < self.right and y >= self.top and y < self.bottom;
    }

    pub fn isEmpty(self: RECT) bool {
        return self.left >= self.right or self.top >= self.bottom;
    }

    pub fn intersect(a: RECT, b: RECT) RECT {
        const l = @max(a.left, b.left);
        const t = @max(a.top, b.top);
        const r = @min(a.right, b.right);
        const bot = @min(a.bottom, b.bottom);
        if (l >= r or t >= bot) return .{};
        return .{ .left = l, .top = t, .right = r, .bottom = bot };
    }

    pub fn unionRect(a: RECT, b: RECT) RECT {
        if (a.isEmpty()) return b;
        if (b.isEmpty()) return a;
        return .{
            .left = @min(a.left, b.left),
            .top = @min(a.top, b.top),
            .right = @max(a.right, b.right),
            .bottom = @max(a.bottom, b.bottom),
        };
    }
};

pub const MSG = extern struct {
    hwnd: usize = 0,
    message: u32 = 0,
    wParam: usize = 0,
    lParam: isize = 0,
    time: u32 = 0,
    pt: POINT = .{},
};

pub const PAINTSTRUCT = extern struct {
    hdc: usize = 0,
    fErase: i32 = 0,
    rcPaint: RECT = .{},
    fRestore: i32 = 0,
    fIncUpdate: i32 = 0,
    rgbReserved: [32]u8 = @splat(0),
};

pub const WNDCLASSA = extern struct {
    style: u32 = 0,
    lpfnWndProc: usize = 0,
    cbClsExtra: i32 = 0,
    cbWndExtra: i32 = 0,
    hInstance: usize = 0,
    hIcon: usize = 0,
    hCursor: usize = 0,
    hbrBackground: usize = 0,
    lpszMenuName: ?[*:0]const u8 = null,
    lpszClassName: ?[*:0]const u8 = null,
};

pub const WNDCLASSW = extern struct {
    style: u32 = 0,
    lpfnWndProc: usize = 0,
    cbClsExtra: i32 = 0,
    cbWndExtra: i32 = 0,
    hInstance: usize = 0,
    hIcon: usize = 0,
    hCursor: usize = 0,
    hbrBackground: usize = 0,
    lpszMenuName: ?[*:0]const u16 = null,
    lpszClassName: ?[*:0]const u16 = null,
};

pub const WNDCLASSEXA = extern struct {
    cbSize: u32 = @sizeOf(WNDCLASSEXA),
    style: u32 = 0,
    lpfnWndProc: usize = 0,
    cbClsExtra: i32 = 0,
    cbWndExtra: i32 = 0,
    hInstance: usize = 0,
    hIcon: usize = 0,
    hCursor: usize = 0,
    hbrBackground: usize = 0,
    lpszMenuName: ?[*:0]const u8 = null,
    lpszClassName: ?[*:0]const u8 = null,
    hIconSm: usize = 0,
};

pub const WNDCLASSEXW = extern struct {
    cbSize: u32 = @sizeOf(WNDCLASSEXW),
    style: u32 = 0,
    lpfnWndProc: usize = 0,
    cbClsExtra: i32 = 0,
    cbWndExtra: i32 = 0,
    hInstance: usize = 0,
    hIcon: usize = 0,
    hCursor: usize = 0,
    hbrBackground: usize = 0,
    lpszMenuName: ?[*:0]const u16 = null,
    lpszClassName: ?[*:0]const u16 = null,
    hIconSm: usize = 0,
};

pub const MONITORINFO = extern struct {
    cbSize: u32 = @sizeOf(MONITORINFO),
    rcMonitor: RECT = .{},
    rcWork: RECT = .{},
    dwFlags: u32 = 0,
};

pub const MONITORINFOEXA = extern struct {
    cbSize: u32 = @sizeOf(MONITORINFOEXA),
    rcMonitor: RECT = .{},
    rcWork: RECT = .{},
    dwFlags: u32 = 0,
    szDevice: [32]u8 = @splat(0),
};

pub const MONITORINFOEXW = extern struct {
    cbSize: u32 = @sizeOf(MONITORINFOEXW),
    rcMonitor: RECT = .{},
    rcWork: RECT = .{},
    dwFlags: u32 = 0,
    szDevice: [32]u16 = @splat(0),
};

pub const DEVMODEA = extern struct {
    dmDeviceName: [32]u8 = @splat(0),
    dmSpecVersion: u16 = 0x0401,
    dmDriverVersion: u16 = 0x0100,
    dmSize: u16 = @sizeOf(DEVMODEA),
    dmDriverExtra: u16 = 0,
    dmFields: u32 = 0,
    dmPositionX: i32 = 0,
    dmPositionY: i32 = 0,
    dmDisplayOrientation: u32 = 0,
    dmDisplayFixedOutput: u32 = 0,
    dmColor: i16 = 2,
    dmDuplex: i16 = 1,
    dmYResolution: i16 = 96,
    dmTTOption: i16 = 0,
    dmCollate: i16 = 0,
    dmFormName: [32]u8 = @splat(0),
    dmLogPixels: u16 = 96,
    dmBitsPerPel: u32 = 32,
    dmPelsWidth: u32 = 1920,
    dmPelsHeight: u32 = 1080,
    dmDisplayFlags: u32 = 0,
    dmDisplayFrequency: u32 = 60,
    dmICMMethod: u32 = 0,
    dmICMIntent: u32 = 0,
    dmMediaType: u32 = 0,
    dmDitherType: u32 = 0,
    dmReserved1: u32 = 0,
    dmReserved2: u32 = 0,
    dmPanningWidth: u32 = 0,
    dmPanningHeight: u32 = 0,
};

pub const DEVMODEW = extern struct {
    dmDeviceName: [32]u16 = @splat(0),
    dmSpecVersion: u16 = 0x0401,
    dmDriverVersion: u16 = 0x0100,
    dmSize: u16 = @sizeOf(DEVMODEW),
    dmDriverExtra: u16 = 0,
    dmFields: u32 = 0,
    dmPositionX: i32 = 0,
    dmPositionY: i32 = 0,
    dmDisplayOrientation: u32 = 0,
    dmDisplayFixedOutput: u32 = 0,
    dmColor: i16 = 2,
    dmDuplex: i16 = 1,
    dmYResolution: i16 = 96,
    dmTTOption: i16 = 0,
    dmCollate: i16 = 0,
    dmFormName: [32]u16 = @splat(0),
    dmLogPixels: u16 = 96,
    dmBitsPerPel: u32 = 32,
    dmPelsWidth: u32 = 1920,
    dmPelsHeight: u32 = 1080,
    dmDisplayFlags: u32 = 0,
    dmDisplayFrequency: u32 = 60,
    dmICMMethod: u32 = 0,
    dmICMIntent: u32 = 0,
    dmMediaType: u32 = 0,
    dmDitherType: u32 = 0,
    dmReserved1: u32 = 0,
    dmReserved2: u32 = 0,
    dmPanningWidth: u32 = 0,
    dmPanningHeight: u32 = 0,
};

pub const BITMAP = extern struct {
    bmType: i32 = 0,
    bmWidth: i32 = 0,
    bmHeight: i32 = 0,
    bmWidthBytes: i32 = 0,
    bmPlanes: u16 = 1,
    bmBitsPixel: u16 = 32,
    bmBits: ?*anyopaque = null,
};

pub const BITMAPINFOHEADER = extern struct {
    biSize: u32 = @sizeOf(BITMAPINFOHEADER),
    biWidth: i32 = 0,
    biHeight: i32 = 0,
    biPlanes: u16 = 1,
    biBitCount: u16 = 32,
    biCompression: u32 = 0,
    biSizeImage: u32 = 0,
    biXPelsPerMeter: i32 = 0,
    biYPelsPerMeter: i32 = 0,
    biClrUsed: u32 = 0,
    biClrImportant: u32 = 0,
};

pub const RGBQUAD = extern struct {
    rgbBlue: u8 = 0,
    rgbGreen: u8 = 0,
    rgbRed: u8 = 0,
    rgbReserved: u8 = 0,
};

pub const BITMAPINFO = extern struct {
    bmiHeader: BITMAPINFOHEADER = .{},
    bmiColors: [1]RGBQUAD = .{.{}},
};

pub const LOGBRUSH = extern struct {
    lbStyle: u32 = 0,
    lbColor: u32 = 0,
    lbHatch: usize = 0,
};

pub const LOGPEN = extern struct {
    lopnStyle: u32 = 0,
    lopnWidth: POINT = .{},
    lopnColor: u32 = 0,
};

pub const LOGFONTA = extern struct {
    lfHeight: i32 = -16,
    lfWidth: i32 = 8,
    lfEscapement: i32 = 0,
    lfOrientation: i32 = 0,
    lfWeight: i32 = 400,
    lfItalic: u8 = 0,
    lfUnderline: u8 = 0,
    lfStrikeOut: u8 = 0,
    lfCharSet: u8 = 0,
    lfOutPrecision: u8 = 0,
    lfClipPrecision: u8 = 0,
    lfQuality: u8 = 0,
    lfPitchAndFamily: u8 = 0,
    lfFaceName: [32]u8 = @splat(0),
};

pub const LOGFONTW = extern struct {
    lfHeight: i32 = -16,
    lfWidth: i32 = 8,
    lfEscapement: i32 = 0,
    lfOrientation: i32 = 0,
    lfWeight: i32 = 400,
    lfItalic: u8 = 0,
    lfUnderline: u8 = 0,
    lfStrikeOut: u8 = 0,
    lfCharSet: u8 = 0,
    lfOutPrecision: u8 = 0,
    lfClipPrecision: u8 = 0,
    lfQuality: u8 = 0,
    lfPitchAndFamily: u8 = 0,
    lfFaceName: [32]u16 = @splat(0),
};

pub const TEXTMETRICA = extern struct {
    tmHeight: i32 = 16,
    tmAscent: i32 = 13,
    tmDescent: i32 = 3,
    tmInternalLeading: i32 = 2,
    tmExternalLeading: i32 = 0,
    tmAveCharWidth: i32 = 8,
    tmMaxCharWidth: i32 = 16,
    tmWeight: i32 = 400,
    tmOverhang: i32 = 0,
    tmDigitizedAspectX: i32 = 96,
    tmDigitizedAspectY: i32 = 96,
    tmFirstChar: u8 = 32,
    tmLastChar: u8 = 255,
    tmDefaultChar: u8 = '?',
    tmBreakChar: u8 = ' ',
    tmItalic: u8 = 0,
    tmUnderlined: u8 = 0,
    tmStruckOut: u8 = 0,
    tmPitchAndFamily: u8 = 0x22,
    tmCharSet: u8 = 0,
};

pub const TEXTMETRICW = extern struct {
    tmHeight: i32 = 16,
    tmAscent: i32 = 13,
    tmDescent: i32 = 3,
    tmInternalLeading: i32 = 2,
    tmExternalLeading: i32 = 0,
    tmAveCharWidth: i32 = 8,
    tmMaxCharWidth: i32 = 16,
    tmWeight: i32 = 400,
    tmOverhang: i32 = 0,
    tmDigitizedAspectX: i32 = 96,
    tmDigitizedAspectY: i32 = 96,
    tmFirstChar: u16 = 32,
    tmLastChar: u16 = 0xFFFF,
    tmDefaultChar: u16 = '?',
    tmBreakChar: u16 = ' ',
    tmItalic: u8 = 0,
    tmUnderlined: u8 = 0,
    tmStruckOut: u8 = 0,
    tmPitchAndFamily: u8 = 0x22,
    tmCharSet: u8 = 0,
};

pub const BLENDFUNCTION = extern struct {
    BlendOp: u8 = 0, // AC_SRC_OVER = 0
    BlendFlags: u8 = 0,
    SourceConstantAlpha: u8 = 255,
    AlphaFormat: u8 = 0, // AC_SRC_ALPHA = 1
};

pub const TRIVERTEX = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    Red: u16 = 0,
    Green: u16 = 0,
    Blue: u16 = 0,
    Alpha: u16 = 0,
};

pub const GRADIENT_RECT = extern struct {
    UpperLeft: u32 = 0,
    LowerRight: u32 = 0,
};

pub const GRADIENT_TRIANGLE = extern struct {
    Vertex1: u32 = 0,
    Vertex2: u32 = 0,
    Vertex3: u32 = 0,
};

pub const PIXELFORMATDESCRIPTOR = extern struct {
    nSize: u16 = @sizeOf(PIXELFORMATDESCRIPTOR),
    nVersion: u16 = 1,
    dwFlags: u32 = 0x00000025, // PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER
    iPixelType: u8 = 0, // PFD_TYPE_RGBA
    cColorBits: u8 = 32,
    cRedBits: u8 = 8,
    cRedShift: u8 = 16,
    cGreenBits: u8 = 8,
    cGreenShift: u8 = 8,
    cBlueBits: u8 = 8,
    cBlueShift: u8 = 0,
    cAlphaBits: u8 = 8,
    cAlphaShift: u8 = 24,
    cAccumBits: u8 = 0,
    cAccumRedBits: u8 = 0,
    cAccumGreenBits: u8 = 0,
    cAccumBlueBits: u8 = 0,
    cAccumAlphaBits: u8 = 0,
    cDepthBits: u8 = 24,
    cStencilBits: u8 = 8,
    cAuxBuffers: u8 = 0,
    iLayerType: u8 = 0,
    bReserved: u8 = 0,
    dwLayerMask: u32 = 0,
    dwVisibleMask: u32 = 0,
    dwDamageMask: u32 = 0,
};

pub const MARGINS = extern struct {
    cxLeftWidth: i32 = 0,
    cxRightWidth: i32 = 0,
    cyTopHeight: i32 = 0,
    cyBottomHeight: i32 = 0,
};

pub const UNSIGNED_RATIO = extern struct {
    uiNumerator: u32 = 60000,
    uiDenominator: u32 = 1000,
};

pub const DWM_TIMING_INFO = extern struct {
    cbSize: u32 = @sizeOf(DWM_TIMING_INFO),
    rateRefresh: UNSIGNED_RATIO = .{},
    qpcRefreshPeriod: u64 = 166667,
    rateCompose: UNSIGNED_RATIO = .{},
    qpcVBlank: u64 = 0,
    cRefresh: u64 = 0,
    cDXRefresh: u32 = 0,
    qpcCompose: u64 = 0,
    cFrame: u64 = 0,
    cDXPresent: u32 = 0,
    cRefreshFrame: u64 = 0,
    cFrameSubmitted: u64 = 0,
    cDXPresentSubmitted: u32 = 0,
    cFrameConfirmed: u64 = 0,
    cDXPresentConfirmed: u32 = 0,
    cRefreshConfirmed: u64 = 0,
    cDXRefreshConfirmed: u32 = 0,
    cFramesLate: u64 = 0,
    cFramesOutstanding: u32 = 0,
    cFrameDisplayed: u64 = 0,
    qpcFrameDisplayed: u64 = 0,
    cRefreshFrameDisplayed: u64 = 0,
    cFrameComplete: u64 = 0,
    qpcFrameComplete: u64 = 0,
    cFramePending: u64 = 0,
    qpcFramePending: u64 = 0,
    cFramesDisplayed: u64 = 0,
    cFramesComplete: u64 = 0,
    cFramesPending: u64 = 0,
    cFramesAvailable: u64 = 0,
    cFramesDropped: u64 = 0,
    cFramesMissed: u64 = 0,
    cRefreshNextDisplayed: u64 = 0,
    cRefreshNextPresented: u64 = 0,
    cRefreshesDisplayed: u64 = 0,
    cRefreshesPresented: u64 = 0,
    cRefreshStarted: u64 = 0,
    cPixelsReceived: u64 = 0,
    cPixelsDrawn: u64 = 0,
    cBuffersEmpty: u64 = 0,
};

pub const COMPOSITIONFORM = extern struct {
    dwStyle: u32 = 0,
    ptCurrentPos: POINT = .{},
    rcArea: RECT = .{},
};

pub const CANDIDATEFORM = extern struct {
    dwIndex: u32 = 0,
    dwStyle: u32 = 0,
    ptCurrentPos: POINT = .{},
    rcArea: RECT = .{},
};

pub const DOC_INFO_1A = extern struct {
    pDocName: ?[*:0]const u8 = null,
    pOutputFile: ?[*:0]const u8 = null,
    pDatatype: ?[*:0]const u8 = null,
};

pub const DOC_INFO_1W = extern struct {
    pDocName: ?[*:0]const u16 = null,
    pOutputFile: ?[*:0]const u16 = null,
    pDatatype: ?[*:0]const u16 = null,
};

pub const PRINTER_INFO_1A = extern struct {
    Flags: u32 = 0,
    pDescription: ?[*:0]const u8 = null,
    pName: ?[*:0]const u8 = null,
    pComment: ?[*:0]const u8 = null,
};

pub const PRINTER_INFO_1W = extern struct {
    Flags: u32 = 0,
    pDescription: ?[*:0]const u16 = null,
    pName: ?[*:0]const u16 = null,
    pComment: ?[*:0]const u16 = null,
};

pub const PRINTER_INFO_4A = extern struct {
    pPrinterName: ?[*:0]const u8 = null,
    pServerName: ?[*:0]const u8 = null,
    Attributes: u32 = 0,
};

pub const PRINTER_INFO_4W = extern struct {
    pPrinterName: ?[*:0]const u16 = null,
    pServerName: ?[*:0]const u16 = null,
    Attributes: u32 = 0,
};

// Window Messages
pub const WM_NULL: u32 = 0x0000;
pub const WM_CREATE: u32 = 0x0001;
pub const WM_DESTROY: u32 = 0x0002;
pub const WM_MOVE: u32 = 0x0003;
pub const WM_SIZE: u32 = 0x0005;
pub const WM_ACTIVATE: u32 = 0x0006;
pub const WM_SETFOCUS: u32 = 0x0007;
pub const WM_KILLFOCUS: u32 = 0x0008;
pub const WM_ENABLE: u32 = 0x000A;
pub const WM_SETTEXT: u32 = 0x000C;
pub const WM_GETTEXT: u32 = 0x000D;
pub const WM_GETTEXTLENGTH: u32 = 0x000E;
pub const WM_PAINT: u32 = 0x000F;
pub const WM_CLOSE: u32 = 0x0010;
pub const WM_QUIT: u32 = 0x0012;
pub const WM_ERASEBKGND: u32 = 0x0014;
pub const WM_SHOWWINDOW: u32 = 0x0018;
pub const WM_NCCREATE: u32 = 0x0081;
pub const WM_NCDESTROY: u32 = 0x0082;
pub const WM_KEYDOWN: u32 = 0x0100;
pub const WM_KEYUP: u32 = 0x0101;
pub const WM_CHAR: u32 = 0x0102;
pub const WM_COMMAND: u32 = 0x0111;
pub const WM_SYSCOMMAND: u32 = 0x0112;
pub const WM_TIMER: u32 = 0x0113;
pub const WM_USER: u32 = 0x0400;

// Window styles & long indices
pub const WS_VISIBLE: u32 = 0x10000000;
pub const WS_DISABLED: u32 = 0x08000000;
pub const WS_CAPTION: u32 = 0x00C00000;
pub const WS_BORDER: u32 = 0x00800000;
pub const WS_THICKFRAME: u32 = 0x00040000;
pub const WS_CHILD: u32 = 0x40000000;

pub const GWL_WNDPROC: i32 = -4;
pub const GWL_HINSTANCE: i32 = -6;
pub const GWL_HWNDPARENT: i32 = -8;
pub const GWL_ID: i32 = -12;
pub const GWL_STYLE: i32 = -16;
pub const GWL_EXSTYLE: i32 = -20;
pub const GWL_USERDATA: i32 = -21;

pub const SW_HIDE: i32 = 0;
pub const SW_SHOWNORMAL: i32 = 1;
pub const SW_SHOW: i32 = 5;
pub const PM_NOREMOVE: u32 = 0x0000;
pub const PM_REMOVE: u32 = 0x0001;

// GDI constants
pub const OBJ_PEN: u32 = 1;
pub const OBJ_BRUSH: u32 = 2;
pub const OBJ_DC: u32 = 3;
pub const OBJ_METADC: u32 = 4;
pub const OBJ_PAL: u32 = 5;
pub const OBJ_FONT: u32 = 6;
pub const OBJ_BITMAP: u32 = 7;
pub const OBJ_REGION: u32 = 8;
pub const OBJ_METAFILE: u32 = 9;
pub const OBJ_MEMDC: u32 = 10;
pub const OBJ_EXTPEN: u32 = 11;
pub const OBJ_ENHMETADC: u32 = 12;
pub const OBJ_ENHMETAFILE: u32 = 13;

pub const WHITE_BRUSH: i32 = 0;
pub const LTGRAY_BRUSH: i32 = 1;
pub const GRAY_BRUSH: i32 = 2;
pub const DKGRAY_BRUSH: i32 = 3;
pub const BLACK_BRUSH: i32 = 4;
pub const NULL_BRUSH: i32 = 5;
pub const WHITE_PEN: i32 = 6;
pub const BLACK_PEN: i32 = 7;
pub const NULL_PEN: i32 = 8;
pub const OEM_FIXED_FONT: i32 = 10;
pub const ANSI_FIXED_FONT: i32 = 11;
pub const ANSI_VAR_FONT: i32 = 12;
pub const SYSTEM_FONT: i32 = 13;
pub const DEVICE_DEFAULT_FONT: i32 = 14;
pub const DEFAULT_PALETTE: i32 = 15;
pub const SYSTEM_FIXED_FONT: i32 = 16;
pub const DEFAULT_GUI_FONT: i32 = 17;
pub const DC_BRUSH: i32 = 18;
pub const DC_PEN: i32 = 19;

pub const STOCK_HANDLE_TAG: usize = 0x80000000;

pub const SRCCOPY: u32 = 0x00CC0020;
pub const SRCPAINT: u32 = 0x00EE0086;
pub const SRCAND: u32 = 0x008800C6;
pub const SRCINVERT: u32 = 0x00660046;
pub const NOTSRCCOPY: u32 = 0x00330008;
pub const PATCOPY: u32 = 0x00F00021;
pub const PATINVERT: u32 = 0x005A0049;
pub const DSTINVERT: u32 = 0x00550009;
pub const BLACKNESS: u32 = 0x00000042;
pub const WHITENESS: u32 = 0x00FF0062;

pub const RGN_AND: i32 = 1;
pub const RGN_OR: i32 = 2;
pub const RGN_XOR: i32 = 3;
pub const RGN_DIFF: i32 = 4;
pub const RGN_COPY: i32 = 5;

pub const ERROR_RGN: i32 = 0;
pub const NULLREGION: i32 = 1;
pub const SIMPLEREGION: i32 = 2;
pub const COMPLEXREGION: i32 = 3;

pub const GRADIENT_FILL_RECT_H: u32 = 0x00000000;
pub const GRADIENT_FILL_RECT_V: u32 = 0x00000001;
pub const GRADIENT_FILL_TRIANGLE: u32 = 0x00000002;

pub const AC_SRC_OVER: u8 = 0x00;
pub const AC_SRC_ALPHA: u8 = 0x01;

pub const CLR_INVALID: u32 = 0xFFFFFFFF;
pub const TRANSPARENT: i32 = 1;
pub const OPAQUE: i32 = 2;

// ============================================================================
// 3. Color Conversion Helpers (COLORREF 0x00BBGGRR <-> DIB BGRA u32 0xAARRGGBB)
// ============================================================================

pub inline fn colorrefToArgb(cr: u32) u32 {
    const r = cr & 0xFF;
    const g = (cr >> 8) & 0xFF;
    const b = (cr >> 16) & 0xFF;
    return 0xFF000000 | (r << 16) | (g << 8) | b;
}

pub inline fn argbToColorref(argb: u32) u32 {
    const r = (argb >> 16) & 0xFF;
    const g = (argb >> 8) & 0xFF;
    const b = argb & 0xFF;
    return (b << 16) | (g << 8) | r;
}

// ============================================================================
// 4. Window Manager State & Implementation
// ============================================================================

pub const DESKTOP_HWND: usize = 0x00010000;
pub const PRIMARY_HMONITOR: usize = 0x00020001;

const MAX_CLASSES: usize = 64;
const MAX_WINDOWS: usize = 64;
const MAX_PROPS_PER_WIN: usize = 16;
const MAX_MSG_QUEUE: usize = 256;
const MAX_TIMERS: usize = 32;
const MAX_CLIPBOARD_SLOTS: usize = 16;
const MAX_CLIPBOARD_FORMATS: usize = 32;
const MAX_MENUS: usize = 32;
const MAX_MENU_ITEMS: usize = 32;

const WndClassSlot = struct {
    used: bool = false,
    atom: u16 = 0,
    style: u32 = 0,
    wndproc: usize = 0,
    cls_extra: i32 = 0,
    wnd_extra: i32 = 0,
    instance: usize = 0,
    icon: usize = 0,
    icon_sm: usize = 0,
    cursor: usize = 0,
    bg_brush: usize = 0,
    name_len: usize = 0,
    name: [64]u8 = @splat(0),
};

const WinPropSlot = struct {
    used: bool = false,
    name_len: usize = 0,
    name: [48]u8 = @splat(0),
    value: usize = 0,
};

const WindowSlot = struct {
    used: bool = false,
    hwnd: usize = 0,
    class_atom: u16 = 0,
    parent: usize = 0,
    menu: usize = 0,
    instance: usize = 0,
    style: u32 = 0,
    ex_style: u32 = 0,
    wndproc: usize = 0,
    userdata: isize = 0,
    control_id: isize = 0,
    rect: RECT = .{},
    visible: bool = false,
    enabled: bool = true,
    needs_paint: bool = false,
    dirty_rect: RECT = .{},
    dpi: u32 = 96,
    title_len: usize = 0,
    title: [128]u16 = @splat(0),
    props: [MAX_PROPS_PER_WIN]WinPropSlot = @splat(.{}),
    // DWM per-window attributes
    dwm_margins: MARGINS = .{},
    dwm_dark_mode: u32 = 0,
    dwm_corner_pref: u32 = 0,
    dwm_border_color: u32 = 0xFFFFFFFF,
    dwm_caption_color: u32 = 0xFFFFFFFF,
    dwm_text_color: u32 = 0xFFFFFFFF,
    dwm_backdrop: u32 = 0,
    dwm_nc_rendering: u32 = 1,
    // Owned window DC
    window_dc: usize = 0,
};

const TimerSlot = struct {
    used: bool = false,
    hwnd: usize = 0,
    id: usize = 0,
    elapse_ms: u32 = 0,
    proc: usize = 0,
    fired: bool = false,
};

const ClipboardEntry = struct {
    used: bool = false,
    format: u32 = 0,
    handle: usize = 0,
};

const CustomClipFormat = struct {
    used: bool = false,
    id: u32 = 0,
    name_len: usize = 0,
    name: [64]u8 = @splat(0),
};

const MenuItem = struct {
    used: bool = false,
    flags: u32 = 0,
    id_or_submenu: usize = 0,
    text_len: usize = 0,
    text: [64]u8 = @splat(0),
};

const MenuSlot = struct {
    used: bool = false,
    handle: usize = 0,
    is_popup: bool = false,
    count: usize = 0,
    items: [MAX_MENU_ITEMS]MenuItem = @splat(.{}),
};

const CaretState = struct {
    hwnd: usize = 0,
    width: i32 = 2,
    height: i32 = 16,
    pos: POINT = .{},
    visible: bool = false,
};

var g_wm_initialized: bool = false;
var g_classes: [MAX_CLASSES]WndClassSlot = @splat(.{});
var g_next_atom: u16 = 0xC001;

var g_windows: [MAX_WINDOWS]WindowSlot = @splat(.{});
var g_zorder: [MAX_WINDOWS]usize = @splat(0);
var g_zorder_len: usize = 0;
var g_next_hwnd: usize = 0x00010010;

var g_focus_hwnd: usize = 0;
var g_foreground_hwnd: usize = 0;
var g_capture_hwnd: usize = 0;

var g_msg_queue: [MAX_MSG_QUEUE]MSG = @splat(.{});
var g_msg_head: usize = 0;
var g_msg_count: usize = 0;
var g_quit_posted: bool = false;
var g_quit_code: usize = 0;
var g_tick_counter: u32 = 1000;

var g_timers: [MAX_TIMERS]TimerSlot = @splat(.{});
var g_caret: CaretState = .{};

var g_clip_open: bool = false;
var g_clip_owner: usize = 0;
var g_clip_entries: [MAX_CLIPBOARD_SLOTS]ClipboardEntry = @splat(.{});
var g_clip_formats: [MAX_CLIPBOARD_FORMATS]CustomClipFormat = @splat(.{});
var g_next_clip_format: u32 = 0xC000;

var g_menus: [MAX_MENUS]MenuSlot = @splat(.{});
var g_next_menu_handle: usize = 0x00030001;

var g_cursor_pos: POINT = .{ .x = 960, .y = 540 };
var g_current_cursor: usize = 0x00040001;
var g_key_state: [256]u8 = @splat(0);
var g_dpi_aware: bool = false;
var g_dpi_context: isize = -1; // DPI_AWARENESS_CONTEXT_UNAWARE

fn ensureWmInitLocked() void {
    if (g_wm_initialized) return;
    g_wm_initialized = true;
    const builtin_classes = [_][]const u8{
        "VodkaDesktop",
        "BUTTON",
        "EDIT",
        "STATIC",
        "LISTBOX",
        "COMBOBOX",
        "SCROLLBAR",
        "MDICLIENT",
        "#32770",
    };
    for (builtin_classes) |cls| {
        _ = registerClassLocked(cls, 0, @intFromPtr(&defaultWndProc), 0, 0, 0, 0, 0, 0, 0);
    }
}

fn defaultWndProc(hwnd: usize, message: u32, wParam: usize, lParam: isize) callconv(win_cc) isize {
    return defWindowProc(hwnd, message, wParam, lParam);
}

fn copyNameAscii(src: []const u8, dst: []u8) usize {
    const n: usize = @min(src.len, dst.len);
    @memcpy(dst[0..n], src[0..n]);
    return n;
}

fn registerClassLocked(
    name: []const u8,
    style: u32,
    wndproc: usize,
    cls_extra: i32,
    wnd_extra: i32,
    instance: usize,
    icon: usize,
    icon_sm: usize,
    cursor: usize,
    bg_brush: usize,
) u16 {
    if (name.len == 0) return 0;
    for (&g_classes) |*c| {
        if (c.used and utf16.eqlAsciiIgnoreCase(c.name[0..c.name_len], name)) {
            return c.atom;
        }
    }
    for (&g_classes) |*c| {
        if (!c.used) {
            const atom = g_next_atom;
            g_next_atom +%= 1;
            if (g_next_atom < 0xC001) g_next_atom = 0xC001;
            c.* = .{
                .used = true,
                .atom = atom,
                .style = style,
                .wndproc = wndproc,
                .cls_extra = cls_extra,
                .wnd_extra = wnd_extra,
                .instance = instance,
                .icon = icon,
                .icon_sm = icon_sm,
                .cursor = cursor,
                .bg_brush = bg_brush,
            };
            c.name_len = copyNameAscii(name, &c.name);
            return atom;
        }
    }
    return 0;
}

fn findClassLocked(name: []const u8) ?*WndClassSlot {
    for (&g_classes) |*c| {
        if (c.used and utf16.eqlAsciiIgnoreCase(c.name[0..c.name_len], name)) return c;
    }
    return null;
}

fn findClassByAtomLocked(atom: u16) ?*WndClassSlot {
    for (&g_classes) |*c| {
        if (c.used and c.atom == atom) return c;
    }
    return null;
}

fn findWindowLocked(hwnd: usize) ?*WindowSlot {
    if (hwnd == 0) return null;
    for (&g_windows) |*w| {
        if (w.used and w.hwnd == hwnd) return w;
    }
    return null;
}

fn enqueueMsgLocked(msg: MSG) void {
    if (g_msg_count >= MAX_MSG_QUEUE) {
        // Drop oldest to avoid deadlock
        g_msg_head = (g_msg_head + 1) % MAX_MSG_QUEUE;
        g_msg_count -= 1;
    }
    const idx = (g_msg_head + g_msg_count) % MAX_MSG_QUEUE;
    var m = msg;
    g_tick_counter +%= 1;
    if (m.time == 0) m.time = g_tick_counter;
    m.pt = g_cursor_pos;
    g_msg_queue[idx] = m;
    g_msg_count += 1;
}

fn computeClientRect(w: *const WindowSlot) RECT {
    var width = w.rect.right - w.rect.left;
    var height = w.rect.bottom - w.rect.top;
    if ((w.style & WS_CAPTION) == WS_CAPTION) {
        height = @max(0, height - 23);
    }
    if ((w.style & WS_THICKFRAME) != 0) {
        width = @max(0, width - 16);
        height = @max(0, height - 16);
    } else if ((w.style & WS_BORDER) != 0) {
        width = @max(0, width - 2);
        height = @max(0, height - 2);
    }
    return .{ .left = 0, .top = 0, .right = @max(0, width), .bottom = @max(0, height) };
}

fn bringToTopLocked(hwnd: usize) void {
    var found_idx: ?usize = null;
    for (0..g_zorder_len) |i| {
        if (g_zorder[i] == hwnd) {
            found_idx = i;
            break;
        }
    }
    if (found_idx) |idx| {
        var i = idx;
        while (i + 1 < g_zorder_len) : (i += 1) {
            g_zorder[i] = g_zorder[i + 1];
        }
        g_zorder[g_zorder_len - 1] = hwnd;
    } else if (g_zorder_len < MAX_WINDOWS) {
        g_zorder[g_zorder_len] = hwnd;
        g_zorder_len += 1;
    }
}

fn removeFromZOrderLocked(hwnd: usize) void {
    var i: usize = 0;
    while (i < g_zorder_len) {
        if (g_zorder[i] == hwnd) {
            var j = i;
            while (j + 1 < g_zorder_len) : (j += 1) {
                g_zorder[j] = g_zorder[j + 1];
            }
            g_zorder_len -= 1;
            return;
        }
        i += 1;
    }
}

pub fn registerClassAscii(
    name: []const u8,
    style: u32,
    wndproc: usize,
    cls_extra: i32,
    wnd_extra: i32,
    instance: usize,
    icon: usize,
    icon_sm: usize,
    cursor: usize,
    bg_brush: usize,
) u16 {
    g_lock.lock();
    defer g_lock.unlock();
    ensureWmInitLocked();
    return registerClassLocked(name, style, wndproc, cls_extra, wnd_extra, instance, icon, icon_sm, cursor, bg_brush);
}

pub fn unregisterClassAscii(name: []const u8) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    ensureWmInitLocked();
    const cls = findClassLocked(name) orelse return 0;
    cls.used = false;
    return 1;
}

pub fn createWindow(
    ex_style: u32,
    class_name_or_atom: union(enum) { name: []const u8, atom: u16 },
    title_w: []const u16,
    style: u32,
    x_in: i32,
    y_in: i32,
    w_in: i32,
    h_in: i32,
    parent: usize,
    menu: usize,
    instance: usize,
) usize {
    var wndproc: usize = 0;
    var hwnd: usize = 0;

    {
        g_lock.lock();
        defer g_lock.unlock();
        ensureWmInitLocked();

        const cls = switch (class_name_or_atom) {
            .name => |n| findClassLocked(n),
            .atom => |a| findClassByAtomLocked(a),
        } orelse return 0;

        const cw_usedefault: i32 = @bitCast(@as(u32, 0x80000000));
        const x = if (x_in == cw_usedefault) 100 else x_in;
        const y = if (y_in == cw_usedefault) 100 else y_in;
        const width = if (w_in == cw_usedefault or w_in <= 0) 640 else w_in;
        const height = if (h_in == cw_usedefault or h_in <= 0) 480 else h_in;

        for (&g_windows) |*slot| {
            if (!slot.used) {
                hwnd = g_next_hwnd;
                g_next_hwnd += 4;
                const vis = (style & WS_VISIBLE) != 0;
                slot.* = .{
                    .used = true,
                    .hwnd = hwnd,
                    .class_atom = cls.atom,
                    .parent = parent,
                    .menu = menu,
                    .instance = instance,
                    .style = style,
                    .ex_style = ex_style,
                    .wndproc = cls.wndproc,
                    .control_id = @bitCast(menu),
                    .rect = .{ .left = x, .top = y, .right = x + width, .bottom = y + height },
                    .visible = vis,
                    .enabled = (style & WS_DISABLED) == 0,
                    .needs_paint = vis,
                    .dirty_rect = .{ .left = 0, .top = 0, .right = width, .bottom = height },
                };
                const tlen: usize = @min(title_w.len, slot.title.len - 1);
                @memcpy(slot.title[0..tlen], title_w[0..tlen]);
                slot.title[tlen] = 0;
                slot.title_len = tlen;
                bringToTopLocked(hwnd);
                if (vis) {
                    g_foreground_hwnd = hwnd;
                    g_focus_hwnd = hwnd;
                }
                wndproc = cls.wndproc;
                break;
            }
        }
    }

    if (hwnd == 0) return 0;

    // Synchronously dispatch WM_NCCREATE and WM_CREATE to the window procedure
    if (wndproc != 0) {
        const proc: WNDPROC = @ptrFromInt(wndproc);
        _ = proc(hwnd, WM_NCCREATE, 0, 0);
        _ = proc(hwnd, WM_CREATE, 0, 0);
    }
    return hwnd;
}

pub fn destroyWindow(hwnd: usize) i32 {
    var wndproc: usize = 0;
    {
        g_lock.lock();
        defer g_lock.unlock();
        const w = findWindowLocked(hwnd) orelse return 0;
        wndproc = w.wndproc;
    }

    if (wndproc != 0) {
        const proc: WNDPROC = @ptrFromInt(wndproc);
        _ = proc(hwnd, WM_DESTROY, 0, 0);
        _ = proc(hwnd, WM_NCDESTROY, 0, 0);
    }

    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    if (w.window_dc != 0) {
        _ = deleteDcLocked(w.window_dc);
    }
    w.used = false;
    removeFromZOrderLocked(hwnd);
    if (g_focus_hwnd == hwnd) g_focus_hwnd = 0;
    if (g_foreground_hwnd == hwnd) g_foreground_hwnd = 0;
    if (g_capture_hwnd == hwnd) g_capture_hwnd = 0;
    for (&g_timers) |*t| {
        if (t.used and t.hwnd == hwnd) t.used = false;
    }
    return 1;
}

pub fn isWindow(hwnd: usize) i32 {
    if (hwnd == 0) return 0;
    if (hwnd == DESKTOP_HWND) return 1;
    g_lock.lock();
    defer g_lock.unlock();
    return if (findWindowLocked(hwnd) != null) 1 else 0;
}

pub fn isWindowVisible(hwnd: usize) i32 {
    if (hwnd == DESKTOP_HWND) return 1;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    return if (w.visible) 1 else 0;
}

pub fn showWindow(hwnd: usize, cmd: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    const prev: i32 = if (w.visible) 1 else 0;
    const make_vis = (cmd != SW_HIDE);
    w.visible = make_vis;
    if (make_vis) {
        w.style |= WS_VISIBLE;
        w.needs_paint = true;
        w.dirty_rect = computeClientRect(w);
        bringToTopLocked(hwnd);
        g_foreground_hwnd = hwnd;
    } else {
        w.style &= ~WS_VISIBLE;
    }
    enqueueMsgLocked(.{ .hwnd = hwnd, .message = WM_SHOWWINDOW, .wParam = @intFromBool(make_vis) });
    return prev;
}

pub fn updateWindow(hwnd: usize) i32 {
    var wndproc: usize = 0;
    var needs_paint = false;
    {
        g_lock.lock();
        defer g_lock.unlock();
        const w = findWindowLocked(hwnd) orelse return 0;
        needs_paint = w.needs_paint;
        wndproc = w.wndproc;
    }
    if (needs_paint and wndproc != 0) {
        const proc: WNDPROC = @ptrFromInt(wndproc);
        _ = proc(hwnd, WM_PAINT, 0, 0);
    }
    return 1;
}

pub fn enableWindow(hwnd: usize, enable: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    const was_disabled: i32 = if (!w.enabled) 1 else 0;
    w.enabled = (enable != 0);
    if (w.enabled) {
        w.style &= ~WS_DISABLED;
    } else {
        w.style |= WS_DISABLED;
    }
    enqueueMsgLocked(.{ .hwnd = hwnd, .message = WM_ENABLE, .wParam = @intFromBool(w.enabled) });
    return was_disabled;
}

pub fn getWindowRect(hwnd: usize, rect: ?*RECT) i32 {
    const out = rect orelse return 0;
    if (hwnd == DESKTOP_HWND) {
        out.* = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
        return 1;
    }
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    out.* = w.rect;
    return 1;
}

pub fn getClientRect(hwnd: usize, rect: ?*RECT) i32 {
    const out = rect orelse return 0;
    if (hwnd == DESKTOP_HWND) {
        out.* = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
        return 1;
    }
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    out.* = computeClientRect(w);
    return 1;
}

pub fn moveWindow(hwnd: usize, x: i32, y: i32, width: i32, height: i32, repaint: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    w.rect = .{ .left = x, .top = y, .right = x + @max(0, width), .bottom = y + @max(0, height) };
    if (repaint != 0) {
        w.needs_paint = true;
        w.dirty_rect = computeClientRect(w);
    }
    const lp_size: usize = (@as(usize, @intCast(@max(0, height))) << 16) | (@as(usize, @intCast(@max(0, width))) & 0xFFFF);
    enqueueMsgLocked(.{ .hwnd = hwnd, .message = WM_SIZE, .wParam = 0, .lParam = @bitCast(lp_size) });
    return 1;
}

pub fn setWindowPos(hwnd: usize, _: usize, x: i32, y: i32, cx: i32, cy: i32, flags: u32) i32 {
    const SWP_NOSIZE: u32 = 0x0001;
    const SWP_NOMOVE: u32 = 0x0002;
    const SWP_NOZORDER: u32 = 0x0004;
    const SWP_SHOWWINDOW: u32 = 0x0040;
    const SWP_HIDEWINDOW: u32 = 0x0080;

    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    var left = w.rect.left;
    var top = w.rect.top;
    var width = w.rect.right - w.rect.left;
    var height = w.rect.bottom - w.rect.top;
    if ((flags & SWP_NOMOVE) == 0) {
        left = x;
        top = y;
    }
    if ((flags & SWP_NOSIZE) == 0) {
        width = @max(0, cx);
        height = @max(0, cy);
    }
    w.rect = .{ .left = left, .top = top, .right = left + width, .bottom = top + height };
    if ((flags & SWP_NOZORDER) == 0) bringToTopLocked(hwnd);
    if ((flags & SWP_SHOWWINDOW) != 0) {
        w.visible = true;
        w.style |= WS_VISIBLE;
        w.needs_paint = true;
    }
    if ((flags & SWP_HIDEWINDOW) != 0) {
        w.visible = false;
        w.style &= ~WS_VISIBLE;
    }
    return 1;
}

pub fn setWindowTextW(hwnd: usize, text: ?[*:0]const u16) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    const len = utf16.lenW(text);
    const n: usize = @min(len, w.title.len - 1);
    if (text) |p| {
        @memcpy(w.title[0..n], p[0..n]);
    }
    w.title[n] = 0;
    w.title_len = n;
    return 1;
}

pub fn setWindowTextA(hwnd: usize, text: ?[*:0]const u8) i32 {
    var wbuf: [128]u16 = @splat(0);
    if (text) |p| {
        const len = utf16.lenA(p);
        _ = utf16.asciiToUtf16Buf(p[0..len], &wbuf);
    }
    return setWindowTextW(hwnd, @ptrCast(&wbuf));
}

pub fn getWindowTextW(hwnd: usize, buf: ?[*]u16, max_count: i32) i32 {
    const dst = buf orelse return 0;
    if (max_count <= 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse {
        dst[0] = 0;
        return 0;
    };
    const cap: usize = @intCast(max_count - 1);
    const n: usize = @min(w.title_len, cap);
    @memcpy(dst[0..n], w.title[0..n]);
    dst[n] = 0;
    return @intCast(n);
}

pub fn getWindowTextA(hwnd: usize, buf: ?[*]u8, max_count: i32) i32 {
    const dst = buf orelse return 0;
    if (max_count <= 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse {
        dst[0] = 0;
        return 0;
    };
    const cap: usize = @intCast(max_count);
    const n = utf16.utf16ToAsciiBuf(w.title[0..w.title_len], dst[0..cap]);
    return @intCast(n);
}

pub fn getWindowLongPtr(hwnd: usize, index: i32) isize {
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    return switch (index) {
        GWL_WNDPROC => @bitCast(w.wndproc),
        GWL_HINSTANCE => @bitCast(w.instance),
        GWL_HWNDPARENT => @bitCast(w.parent),
        GWL_ID => w.control_id,
        GWL_STYLE => @as(isize, @intCast(@as(i32, @bitCast(w.style)))),
        GWL_EXSTYLE => @as(isize, @intCast(@as(i32, @bitCast(w.ex_style)))),
        GWL_USERDATA => w.userdata,
        else => 0,
    };
}

pub fn setWindowLongPtr(hwnd: usize, index: i32, new_val: isize) isize {
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    const prev: isize = switch (index) {
        GWL_WNDPROC => blk: {
            const old: isize = @bitCast(w.wndproc);
            w.wndproc = @bitCast(new_val);
            break :blk old;
        },
        GWL_HINSTANCE => blk: {
            const old: isize = @bitCast(w.instance);
            w.instance = @bitCast(new_val);
            break :blk old;
        },
        GWL_HWNDPARENT => blk: {
            const old: isize = @bitCast(w.parent);
            w.parent = @bitCast(new_val);
            break :blk old;
        },
        GWL_ID => blk: {
            const old = w.control_id;
            w.control_id = new_val;
            break :blk old;
        },
        GWL_STYLE => blk: {
            const old: isize = @intCast(@as(i32, @bitCast(w.style)));
            w.style = @truncate(@as(usize, @bitCast(new_val)));
            w.visible = (w.style & WS_VISIBLE) != 0;
            break :blk old;
        },
        GWL_EXSTYLE => blk: {
            const old: isize = @intCast(@as(i32, @bitCast(w.ex_style)));
            w.ex_style = @truncate(@as(usize, @bitCast(new_val)));
            break :blk old;
        },
        GWL_USERDATA => blk: {
            const old = w.userdata;
            w.userdata = new_val;
            break :blk old;
        },
        else => 0,
    };
    return prev;
}

pub fn setPropAscii(hwnd: usize, name: []const u8, data: usize) i32 {
    if (name.len == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    for (&w.props) |*p| {
        if (p.used and utf16.eqlAsciiIgnoreCase(p.name[0..p.name_len], name)) {
            p.value = data;
            return 1;
        }
    }
    for (&w.props) |*p| {
        if (!p.used) {
            p.used = true;
            p.name_len = copyNameAscii(name, &p.name);
            p.value = data;
            return 1;
        }
    }
    return 0;
}

pub fn getPropAscii(hwnd: usize, name: []const u8) usize {
    if (name.len == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    for (&w.props) |*p| {
        if (p.used and utf16.eqlAsciiIgnoreCase(p.name[0..p.name_len], name)) {
            return p.value;
        }
    }
    return 0;
}

pub fn removePropAscii(hwnd: usize, name: []const u8) usize {
    if (name.len == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    for (&w.props) |*p| {
        if (p.used and utf16.eqlAsciiIgnoreCase(p.name[0..p.name_len], name)) {
            const old = p.value;
            p.used = false;
            return old;
        }
    }
    return 0;
}

pub fn defWindowProc(hwnd: usize, message: u32, wParam: usize, lParam: isize) isize {
    _ = wParam;
    _ = lParam;
    switch (message) {
        WM_NCCREATE => return 1,
        WM_CLOSE => {
            _ = destroyWindow(hwnd);
            return 0;
        },
        WM_ERASEBKGND => return 1,
        WM_PAINT => {
            g_lock.lock();
            if (findWindowLocked(hwnd)) |w| {
                w.needs_paint = false;
            }
            g_lock.unlock();
            return 0;
        },
        else => return 0,
    }
}

pub fn postMessage(hwnd: usize, message: u32, wParam: usize, lParam: isize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    enqueueMsgLocked(.{ .hwnd = hwnd, .message = message, .wParam = wParam, .lParam = lParam });
    return 1;
}

pub fn postQuitMessage(exit_code: i32) void {
    g_lock.lock();
    defer g_lock.unlock();
    g_quit_posted = true;
    g_quit_code = @bitCast(@as(isize, exit_code));
}

pub fn peekMessage(out_msg: ?*MSG, hwnd_filter: usize, min_f: u32, max_f: u32, remove_flags: u32) i32 {
    const dst = out_msg orelse return 0;
    const remove = (remove_flags & PM_REMOVE) != 0;

    g_lock.lock();
    defer g_lock.unlock();

    // 1. Check posted queue
    var i: usize = 0;
    while (i < g_msg_count) : (i += 1) {
        const idx = (g_msg_head + i) % MAX_MSG_QUEUE;
        const m = g_msg_queue[idx];
        const hwnd_ok = (hwnd_filter == 0 or m.hwnd == hwnd_filter);
        const range_ok = (min_f == 0 and max_f == 0) or (m.message >= min_f and m.message <= max_f);
        if (hwnd_ok and range_ok) {
            dst.* = m;
            if (remove) {
                var j = i;
                while (j + 1 < g_msg_count) : (j += 1) {
                    const cur = (g_msg_head + j) % MAX_MSG_QUEUE;
                    const nxt = (g_msg_head + j + 1) % MAX_MSG_QUEUE;
                    g_msg_queue[cur] = g_msg_queue[nxt];
                }
                g_msg_count -= 1;
            }
            return 1;
        }
    }

    // 2. Synthesize WM_PAINT for any dirty visible window
    if ((min_f == 0 and max_f == 0) or (WM_PAINT >= min_f and WM_PAINT <= max_f)) {
        for (&g_windows) |*w| {
            if (w.used and w.visible and w.needs_paint and (hwnd_filter == 0 or w.hwnd == hwnd_filter)) {
                if (remove) w.needs_paint = false;
                g_tick_counter +%= 1;
                dst.* = .{ .hwnd = w.hwnd, .message = WM_PAINT, .time = g_tick_counter, .pt = g_cursor_pos };
                return 1;
            }
        }
    }

    // 3. Synthesize WM_TIMER for pending timers
    if ((min_f == 0 and max_f == 0) or (WM_TIMER >= min_f and WM_TIMER <= max_f)) {
        for (&g_timers) |*t| {
            if (t.used and !t.fired and (hwnd_filter == 0 or t.hwnd == hwnd_filter)) {
                if (remove) t.fired = true;
                g_tick_counter +%= 1;
                dst.* = .{
                    .hwnd = t.hwnd,
                    .message = WM_TIMER,
                    .wParam = t.id,
                    .lParam = @bitCast(t.proc),
                    .time = g_tick_counter,
                    .pt = g_cursor_pos,
                };
                return 1;
            }
        }
    }

    // 4. Synthesize WM_QUIT
    if (g_quit_posted) {
        if (remove) g_quit_posted = false;
        g_tick_counter +%= 1;
        dst.* = .{ .hwnd = 0, .message = WM_QUIT, .wParam = g_quit_code, .time = g_tick_counter, .pt = g_cursor_pos };
        return 1;
    }

    return 0;
}

pub fn getMessage(out_msg: ?*MSG, hwnd_filter: usize, min_f: u32, max_f: u32) i32 {
    const dst = out_msg orelse return -1;
    if (peekMessage(dst, hwnd_filter, min_f, max_f, PM_REMOVE) == 0) {
        // Non-blocking from-scratch behavior: return 0 (WM_QUIT) if queue empty
        dst.* = .{ .hwnd = 0, .message = WM_QUIT, .wParam = 0 };
        return 0;
    }
    return if (dst.message == WM_QUIT) 0 else 1;
}

pub fn translateMessage(msg: ?*const MSG) i32 {
    const m = msg orelse return 0;
    if (m.message == WM_KEYDOWN) {
        if (m.wParam >= 0x20 and m.wParam <= 0x7E) {
            _ = postMessage(m.hwnd, WM_CHAR, m.wParam, m.lParam);
            return 1;
        }
    }
    return 0;
}

pub fn dispatchMessage(msg: ?*const MSG) isize {
    const m = msg orelse return 0;
    if (m.message == WM_TIMER and m.lParam != 0) {
        const tp: TIMERPROC = @ptrFromInt(@as(usize, @bitCast(m.lParam)));
        tp(m.hwnd, WM_TIMER, m.wParam, m.time);
        return 0;
    }
    return sendMessage(m.hwnd, m.message, m.wParam, m.lParam);
}

pub fn sendMessage(hwnd: usize, message: u32, wParam: usize, lParam: isize) isize {
    var wndproc: usize = 0;
    {
        g_lock.lock();
        defer g_lock.unlock();
        const w = findWindowLocked(hwnd) orelse return 0;
        wndproc = w.wndproc;
    }
    if (wndproc != 0) {
        const proc: WNDPROC = @ptrFromInt(wndproc);
        return proc(hwnd, message, wParam, lParam);
    }
    return defWindowProc(hwnd, message, wParam, lParam);
}

pub fn invalidateRect(hwnd: usize, rect: ?*const RECT, _: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    w.needs_paint = true;
    w.dirty_rect = if (rect) |r| r.* else computeClientRect(w);
    return 1;
}

pub fn beginPaint(hwnd: usize, ps: ?*PAINTSTRUCT) usize {
    const out = ps orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return 0;
    const hdc = getWindowDcLocked(w);
    w.needs_paint = false;
    out.* = .{
        .hdc = hdc,
        .fErase = 1,
        .rcPaint = if (w.dirty_rect.isEmpty()) computeClientRect(w) else w.dirty_rect,
    };
    return hdc;
}

pub fn endPaint(hwnd: usize, _: ?*const PAINTSTRUCT) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (findWindowLocked(hwnd)) |w| {
        w.needs_paint = false;
        return 1;
    }
    return 0;
}

pub fn getDC(hwnd: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    if (hwnd == 0 or hwnd == DESKTOP_HWND) {
        return createDcLocked(0, false);
    }
    const w = findWindowLocked(hwnd) orelse return createDcLocked(0, false);
    return getWindowDcLocked(w);
}

pub fn releaseDC(hwnd: usize, hdc: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (hwnd != 0 and hwnd != DESKTOP_HWND) {
        if (findWindowLocked(hwnd)) |w| {
            if (w.window_dc == hdc) return 1;
        }
    }
    return if (deleteDcLocked(hdc)) 1 else 0;
}

pub fn setTimer(hwnd: usize, id: usize, elapse_ms: u32, proc: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    const tid = if (id != 0) id else 1;
    for (&g_timers) |*t| {
        if (t.used and t.hwnd == hwnd and t.id == tid) {
            t.elapse_ms = elapse_ms;
            t.proc = proc;
            t.fired = false;
            return tid;
        }
    }
    for (&g_timers) |*t| {
        if (!t.used) {
            t.* = .{ .used = true, .hwnd = hwnd, .id = tid, .elapse_ms = elapse_ms, .proc = proc, .fired = false };
            return tid;
        }
    }
    return 0;
}

pub fn killTimer(hwnd: usize, id: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_timers) |*t| {
        if (t.used and t.hwnd == hwnd and t.id == id) {
            t.used = false;
            return 1;
        }
    }
    return 0;
}

// Caret
pub fn createCaret(hwnd: usize, width: i32, height: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_caret = .{ .hwnd = hwnd, .width = @max(1, width), .height = @max(1, height), .pos = .{}, .visible = false };
    return 1;
}

pub fn destroyCaret() i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_caret = .{};
    return 1;
}

pub fn setCaretPos(x: i32, y: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_caret.pos = .{ .x = x, .y = y };
    return 1;
}

pub fn getCaretPos(pt: ?*POINT) i32 {
    const out = pt orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    out.* = g_caret.pos;
    return 1;
}

// Clipboard
pub fn openClipboard(hwnd: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_clip_open = true;
    g_clip_owner = hwnd;
    return 1;
}

pub fn closeClipboard() i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_clip_open = false;
    return 1;
}

pub fn emptyClipboard() i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (!g_clip_open) return 0;
    for (&g_clip_entries) |*e| e.* = .{};
    return 1;
}

pub fn setClipboardData(format: u32, data_handle: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    if (!g_clip_open) return 0;
    for (&g_clip_entries) |*e| {
        if (e.used and e.format == format) {
            e.handle = data_handle;
            return data_handle;
        }
    }
    for (&g_clip_entries) |*e| {
        if (!e.used) {
            e.* = .{ .used = true, .format = format, .handle = data_handle };
            return data_handle;
        }
    }
    return 0;
}

pub fn getClipboardData(format: u32) usize {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_clip_entries) |*e| {
        if (e.used and e.format == format) return e.handle;
    }
    return 0;
}

pub fn isClipboardFormatAvailable(format: u32) i32 {
    return if (getClipboardData(format) != 0) 1 else 0;
}

pub fn registerClipboardFormatAscii(name: []const u8) u32 {
    if (name.len == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_clip_formats) |*f| {
        if (f.used and utf16.eqlAsciiIgnoreCase(f.name[0..f.name_len], name)) return f.id;
    }
    for (&g_clip_formats) |*f| {
        if (!f.used) {
            const id = g_next_clip_format;
            g_next_clip_format +%= 1;
            f.* = .{ .used = true, .id = id };
            f.name_len = copyNameAscii(name, &f.name);
            return id;
        }
    }
    return 0;
}

// Input, Cursor, Focus, Capture, Enum, Find
pub fn setKeyState(vk: u8, pressed: bool) void {
    g_lock.lock();
    defer g_lock.unlock();
    g_key_state[vk] = if (pressed) 0x80 else 0x00;
}

pub fn getKeyState(vk: i32) i16 {
    if (vk < 0 or vk >= 256) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const s = g_key_state[@intCast(vk)];
    return if ((s & 0x80) != 0) @bitCast(@as(u16, 0x8000)) else 0;
}

pub fn getAsyncKeyState(vk: i32) i16 {
    return getKeyState(vk);
}

pub fn getCursorPos(pt: ?*POINT) i32 {
    const out = pt orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    out.* = g_cursor_pos;
    return 1;
}

pub fn setCursorPos(x: i32, y: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_cursor_pos = .{ .x = x, .y = y };
    return 1;
}

pub fn setCursor(hcursor: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    const prev = g_current_cursor;
    g_current_cursor = hcursor;
    return prev;
}

pub fn getForegroundWindow() usize {
    g_lock.lock();
    defer g_lock.unlock();
    return if (g_foreground_hwnd != 0) g_foreground_hwnd else DESKTOP_HWND;
}

pub fn setForegroundWindow(hwnd: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (hwnd != DESKTOP_HWND and findWindowLocked(hwnd) == null) return 0;
    g_foreground_hwnd = hwnd;
    if (hwnd != DESKTOP_HWND) bringToTopLocked(hwnd);
    return 1;
}

pub fn getFocus() usize {
    g_lock.lock();
    defer g_lock.unlock();
    return g_focus_hwnd;
}

pub fn setFocus(hwnd: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    const prev = g_focus_hwnd;
    if (prev != hwnd) {
        if (prev != 0) enqueueMsgLocked(.{ .hwnd = prev, .message = WM_KILLFOCUS, .wParam = hwnd });
        g_focus_hwnd = hwnd;
        if (hwnd != 0) enqueueMsgLocked(.{ .hwnd = hwnd, .message = WM_SETFOCUS, .wParam = prev });
    }
    return prev;
}

pub fn setCapture(hwnd: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    const prev = g_capture_hwnd;
    g_capture_hwnd = hwnd;
    return prev;
}

pub fn releaseCapture() i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_capture_hwnd = 0;
    return 1;
}

pub fn enumWindows(cb: ?WNDENUMPROC, lparam: isize) i32 {
    const func = cb orelse return 0;
    var snapshot: [MAX_WINDOWS]usize = @splat(0);
    var count: usize = 0;
    {
        g_lock.lock();
        defer g_lock.unlock();
        for (0..g_zorder_len) |i| {
            const h = g_zorder[i];
            if (findWindowLocked(h)) |w| {
                if (w.parent == 0) {
                    snapshot[count] = h;
                    count += 1;
                }
            }
        }
    }
    for (0..count) |i| {
        if (func(snapshot[i], lparam) == 0) return 0;
    }
    return 1;
}

pub fn findWindowAscii(class_opt: ?[]const u8, title_opt: ?[]const u8) usize {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_windows) |*w| {
        if (!w.used) continue;
        if (class_opt) |cname| {
            const cls = findClassByAtomLocked(w.class_atom) orelse continue;
            if (!utf16.eqlAsciiIgnoreCase(cls.name[0..cls.name_len], cname)) continue;
        }
        if (title_opt) |tname| {
            if (!utf16.eqlUtf16IgnoreCaseAscii(w.title[0..w.title_len], tname)) continue;
        }
        return w.hwnd;
    }
    return 0;
}

// Menus
pub fn createMenu(is_popup: bool) usize {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_menus) |*m| {
        if (!m.used) {
            const h = g_next_menu_handle;
            g_next_menu_handle += 4;
            m.* = .{ .used = true, .handle = h, .is_popup = is_popup };
            return h;
        }
    }
    return 0;
}

pub fn appendMenuAscii(hmenu: usize, flags: u32, id: usize, text: []const u8) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_menus) |*m| {
        if (m.used and m.handle == hmenu) {
            if (m.count >= MAX_MENU_ITEMS) return 0;
            var item = &m.items[m.count];
            item.* = .{ .used = true, .flags = flags, .id_or_submenu = id };
            item.text_len = copyNameAscii(text, &item.text);
            m.count += 1;
            return 1;
        }
    }
    return 0;
}

pub fn destroyMenu(hmenu: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_menus) |*m| {
        if (m.used and m.handle == hmenu) {
            m.used = false;
            return 1;
        }
    }
    return 0;
}

// Monitors & Display Modes
const DisplayModeDesc = struct { w: u32, h: u32, bpp: u32, hz: u32 };
const g_display_modes = [_]DisplayModeDesc{
    .{ .w = 1920, .h = 1080, .bpp = 32, .hz = 60 },
    .{ .w = 1280, .h = 720, .bpp = 32, .hz = 60 },
    .{ .w = 2560, .h = 1440, .bpp = 32, .hz = 60 },
    .{ .w = 3840, .h = 2160, .bpp = 32, .hz = 60 },
};

pub fn getMonitorInfoA(hmon: usize, info: ?*MONITORINFO) i32 {
    const out = info orelse return 0;
    if (hmon != PRIMARY_HMONITOR and hmon != 0) return 0;
    out.rcMonitor = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    out.rcWork = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1040 };
    out.dwFlags = 1; // MONITORINFOF_PRIMARY
    if (out.cbSize >= @sizeOf(MONITORINFOEXA)) {
        const ex: *MONITORINFOEXA = @ptrCast(@alignCast(out));
        const dev = "\\\\.\\DISPLAY1";
        @memset(&ex.szDevice, 0);
        @memcpy(ex.szDevice[0..dev.len], dev);
    }
    return 1;
}

pub fn getMonitorInfoW(hmon: usize, info: ?*MONITORINFO) i32 {
    const out = info orelse return 0;
    if (hmon != PRIMARY_HMONITOR and hmon != 0) return 0;
    out.rcMonitor = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    out.rcWork = .{ .left = 0, .top = 0, .right = 1920, .bottom = 1040 };
    out.dwFlags = 1;
    if (out.cbSize >= @sizeOf(MONITORINFOEXW)) {
        const ex: *MONITORINFOEXW = @ptrCast(@alignCast(out));
        _ = utf16.asciiToUtf16Buf("\\\\.\\DISPLAY1", &ex.szDevice);
    }
    return 1;
}

pub fn enumDisplayMonitors(hdc: usize, clip: ?*const RECT, cb: ?MONITORENUMPROC, data: isize) i32 {
    const func = cb orelse return 0;
    var mon_rect = RECT{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
    if (clip) |c| {
        mon_rect = RECT.intersect(mon_rect, c.*);
        if (mon_rect.isEmpty()) return 1;
    }
    return func(PRIMARY_HMONITOR, hdc, &mon_rect, data);
}

pub fn enumDisplaySettingsA(mode_num: u32, dm: ?*DEVMODEA) i32 {
    const out = dm orelse return 0;
    const ENUM_CURRENT_SETTINGS: u32 = 0xFFFFFFFF;
    const ENUM_REGISTRY_SETTINGS: u32 = 0xFFFFFFFE;
    const idx: usize = if (mode_num == ENUM_CURRENT_SETTINGS or mode_num == ENUM_REGISTRY_SETTINGS)
        0
    else if (mode_num < g_display_modes.len)
        @intCast(mode_num)
    else
        return 0;

    const m = g_display_modes[idx];
    out.dmSpecVersion = 0x0401;
    out.dmSize = @sizeOf(DEVMODEA);
    out.dmFields = 0x005C0000; // PELSWIDTH | PELSHEIGHT | BITSPERPEL | DISPLAYFREQUENCY
    out.dmBitsPerPel = m.bpp;
    out.dmPelsWidth = m.w;
    out.dmPelsHeight = m.h;
    out.dmDisplayFrequency = m.hz;
    out.dmLogPixels = 96;
    const dev = "\\\\.\\DISPLAY1";
    @memset(&out.dmDeviceName, 0);
    @memcpy(out.dmDeviceName[0..dev.len], dev);
    return 1;
}

pub fn enumDisplaySettingsW(mode_num: u32, dm: ?*DEVMODEW) i32 {
    const out = dm orelse return 0;
    const ENUM_CURRENT_SETTINGS: u32 = 0xFFFFFFFF;
    const ENUM_REGISTRY_SETTINGS: u32 = 0xFFFFFFFE;
    const idx: usize = if (mode_num == ENUM_CURRENT_SETTINGS or mode_num == ENUM_REGISTRY_SETTINGS)
        0
    else if (mode_num < g_display_modes.len)
        @intCast(mode_num)
    else
        return 0;

    const m = g_display_modes[idx];
    out.dmSpecVersion = 0x0401;
    out.dmSize = @sizeOf(DEVMODEW);
    out.dmFields = 0x005C0000;
    out.dmBitsPerPel = m.bpp;
    out.dmPelsWidth = m.w;
    out.dmPelsHeight = m.h;
    out.dmDisplayFrequency = m.hz;
    out.dmLogPixels = 96;
    _ = utf16.asciiToUtf16Buf("\\\\.\\DISPLAY1", &out.dmDeviceName);
    return 1;
}

// DPI & System Metrics
pub fn setProcessDpiAware() i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_dpi_aware = true;
    g_dpi_context = -2; // SYSTEM_AWARE
    return 1;
}

pub fn setProcessDpiAwarenessContext(ctx: isize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_dpi_context = ctx;
    g_dpi_aware = (ctx != -1);
    return 1;
}

pub fn getDpiForWindow(hwnd: usize) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (findWindowLocked(hwnd)) |w| return w.dpi;
    return 96;
}

pub fn getSystemMetrics(index: i32) i32 {
    return switch (index) {
        0 => 1920, // SM_CXSCREEN
        1 => 1080, // SM_CYSCREEN
        2 => 17, // SM_CXVSCROLL
        3 => 17, // SM_CYHSCROLL
        4 => 23, // SM_CYCAPTION
        5 => 1, // SM_CXBORDER
        6 => 1, // SM_CYBORDER
        7 => 3, // SM_CXFIXEDFRAME / SM_CXDLGFRAME
        8 => 3, // SM_CYFIXEDFRAME / SM_CYDLGFRAME
        9 => 17, // SM_CYVTHUMB
        10 => 17, // SM_CXHTHUMB
        11 => 32, // SM_CXICON
        12 => 32, // SM_CYICON
        13 => 32, // SM_CXCURSOR
        14 => 32, // SM_CYCURSOR
        15 => 20, // SM_CYMENU
        16 => 1920, // SM_CXFULLSCREEN
        17 => 1040, // SM_CYFULLSCREEN
        19 => 1, // SM_MOUSEPRESENT
        20 => 17, // SM_CYVSCROLL
        21 => 17, // SM_CXHSCROLL
        23 => 0, // SM_SWAPBUTTON
        28 => 136, // SM_CXMIN
        29 => 39, // SM_CYMIN
        30 => 36, // SM_CXSIZE
        31 => 22, // SM_CYSIZE
        32 => 8, // SM_CXSIZEFRAME / SM_CXFRAME
        33 => 8, // SM_CYSIZEFRAME / SM_CYFRAME
        34 => 136, // SM_CXMINTRACK
        35 => 39, // SM_CYMINTRACK
        36 => 4, // SM_CXDOUBLECLK
        37 => 4, // SM_CYDOUBLECLK
        38 => 75, // SM_CXICONSPACING
        39 => 75, // SM_CYICONSPACING
        43 => 5, // SM_CMOUSEBUTTONS
        45 => 2, // SM_CXEDGE
        46 => 2, // SM_CYEDGE
        49 => 16, // SM_CXSMICON
        50 => 16, // SM_CYSMICON
        51 => 22, // SM_CYSMCAPTION
        52 => 22, // SM_CXSMSIZE
        53 => 22, // SM_CYSMSIZE
        54 => 19, // SM_CXMENUSIZE
        55 => 19, // SM_CYMENUSIZE
        59 => 1936, // SM_CXMAXTRACK
        60 => 1096, // SM_CYMAXTRACK
        61 => 1936, // SM_CXMAXIMIZED
        62 => 1056, // SM_CYMAXIMIZED
        63 => 3, // SM_NETWORK
        67 => 0, // SM_CLEANBOOT
        68 => 4, // SM_CXDRAG
        69 => 4, // SM_CYDRAG
        71 => 15, // SM_CXMENUCHECK
        72 => 15, // SM_CYMENUCHECK
        75 => 1, // SM_MOUSEWHEELPRESENT
        76 => 0, // SM_XVIRTUALSCREEN
        77 => 0, // SM_YVIRTUALSCREEN
        78 => 1920, // SM_CXVIRTUALSCREEN
        79 => 1080, // SM_CYVIRTUALSCREEN
        80 => 1, // SM_CMONITORS
        81 => 1, // SM_SAMEDISPLAYFORMAT
        82 => 1, // SM_IMMENABLED
        83 => 1, // SM_CXFOCUSBORDER
        84 => 1, // SM_CYFOCUSBORDER
        92 => 4, // SM_CXPADDEDBORDER
        else => 0,
    };
}

// ============================================================================
// 5. GDI32 Core Engine (Handle Tables, Pixel Slab, Software Rasterizer, Regions)
// ============================================================================

const MAX_GDI_OBJS: usize = 128;
const MAX_DCS: usize = 64;
const MAX_DC_SAVES: usize = 8;
const MAX_RGN_RECTS: usize = 16;
// 256 KiB pixel slab (65,536 u32 pixels) in .bss — 0 bytes on disk, zero syscalls
const PIXEL_SLAB_CAP: usize = 65536;

var g_pixel_slab: [PIXEL_SLAB_CAP]u32 = undefined;
var g_pixel_slab_used: [PIXEL_SLAB_CAP / 64]u8 = @splat(0); // 64-pixel block allocator (1024 blocks)

fn allocPixelSlabLocked(pixel_count: usize) ?struct { offset: usize, blocks: usize } {
    if (pixel_count == 0 or pixel_count > PIXEL_SLAB_CAP) return null;
    const blocks_needed = (pixel_count + 63) / 64;
    const total_blocks = g_pixel_slab_used.len;
    var run_start: usize = 0;
    var run_len: usize = 0;
    for (0..total_blocks) |i| {
        if (g_pixel_slab_used[i] == 0) {
            if (run_len == 0) run_start = i;
            run_len += 1;
            if (run_len >= blocks_needed) {
                for (run_start .. run_start + blocks_needed) |k| {
                    g_pixel_slab_used[k] = 1;
                }
                const offset = run_start * 64;
                @memset(g_pixel_slab[offset .. offset + pixel_count], 0xFF000000);
                return .{ .offset = offset, .blocks = blocks_needed };
            }
        } else {
            run_len = 0;
        }
    }
    return null;
}

fn freePixelSlabLocked(offset: usize, blocks: usize) void {
    if (blocks == 0) return;
    const start_block = offset / 64;
    const end_block = @min(start_block + blocks, g_pixel_slab_used.len);
    for (start_block..end_block) |k| {
        g_pixel_slab_used[k] = 0;
    }
}

const GdiObjKind = enum(u8) {
    none = 0,
    pen = 1,
    brush = 2,
    font = 3,
    bitmap = 4,
    region = 5,
    palette = 6,
    enhmetafile = 7,
};

const GdiObject = struct {
    used: bool = false,
    handle: usize = 0,
    kind: GdiObjKind = .none,
    // Brush / Pen
    color: u32 = 0, // COLORREF 0x00BBGGRR
    style: u32 = 0,
    width: i32 = 1,
    // Font
    font_height: i32 = 16,
    font_weight: i32 = 400,
    font_italic: u8 = 0,
    font_face_len: usize = 0,
    font_face: [32]u8 = @splat(0),
    // Bitmap / DIB
    bmp_width: u32 = 0,
    bmp_height: u32 = 0,
    bmp_bpp: u16 = 32,
    bmp_top_down: bool = true,
    slab_offset: usize = 0,
    slab_blocks: usize = 0,
    // Region (union of disjoint or overlapping rects, plus bbox)
    rgn_count: usize = 0,
    rgn_rects: [MAX_RGN_RECTS]RECT = @splat(.{}),
};

const DcSavedState = struct {
    pen: usize = STOCK_HANDLE_TAG | @as(usize, @intCast(BLACK_PEN)),
    brush: usize = STOCK_HANDLE_TAG | @as(usize, @intCast(WHITE_BRUSH)),
    font: usize = STOCK_HANDLE_TAG | @as(usize, @intCast(SYSTEM_FONT)),
    bitmap: usize = 0,
    clip_rgn: usize = 0,
    text_color: u32 = 0x00000000,
    bk_color: u32 = 0x00FFFFFF,
    bk_mode: i32 = OPAQUE,
    cur_pos: POINT = .{},
};

const DcSlot = struct {
    used: bool = false,
    handle: usize = 0,
    is_mem_dc: bool = false,
    hwnd: usize = 0,
    state: DcSavedState = .{},
    save_depth: usize = 0,
    saves: [MAX_DC_SAVES]DcSavedState = @splat(.{}),
    pixel_format: i32 = 0,
    pfd: PIXELFORMATDESCRIPTOR = .{},
    swap_count: u32 = 0,
};

var g_gdi_objs: [MAX_GDI_OBJS]GdiObject = @splat(.{});
var g_next_gdi_handle: usize = 0x01000010;

var g_dcs: [MAX_DCS]DcSlot = @splat(.{});
var g_next_dc_handle: usize = 0x02000010;

fn isStockHandle(h: usize) bool {
    return (h & STOCK_HANDLE_TAG) != 0;
}

fn stockBrushColor(h: usize) ?u32 {
    if (!isStockHandle(h)) return null;
    const idx: i32 = @intCast(h & 0xFF);
    return switch (idx) {
        WHITE_BRUSH => 0x00FFFFFF,
        LTGRAY_BRUSH => 0x00C0C0C0,
        GRAY_BRUSH => 0x00808080,
        DKGRAY_BRUSH => 0x00404040,
        BLACK_BRUSH => 0x00000000,
        NULL_BRUSH => null,
        else => 0x00FFFFFF,
    };
}

fn stockPenColor(h: usize) ?u32 {
    if (!isStockHandle(h)) return null;
    const idx: i32 = @intCast(h & 0xFF);
    return switch (idx) {
        WHITE_PEN => 0x00FFFFFF,
        BLACK_PEN => 0x00000000,
        NULL_PEN => null,
        else => 0x00000000,
    };
}

fn findGdiObjLocked(h: usize) ?*GdiObject {
    if (h == 0 or isStockHandle(h)) return null;
    for (&g_gdi_objs) |*o| {
        if (o.used and o.handle == h) return o;
    }
    return null;
}

fn allocGdiObjLocked(kind: GdiObjKind) ?*GdiObject {
    for (&g_gdi_objs) |*o| {
        if (!o.used) {
            const h = g_next_gdi_handle;
            g_next_gdi_handle += 4;
            o.* = .{ .used = true, .handle = h, .kind = kind };
            return o;
        }
    }
    return null;
}

fn findDcLocked(hdc: usize) ?*DcSlot {
    if (hdc == 0) return null;
    for (&g_dcs) |*dc| {
        if (dc.used and dc.handle == hdc) return dc;
    }
    return null;
}

fn createDcLocked(hwnd: usize, is_mem: bool) usize {
    for (&g_dcs) |*dc| {
        if (!dc.used) {
            const h = g_next_dc_handle;
            g_next_dc_handle += 4;
            dc.* = .{
                .used = true,
                .handle = h,
                .is_mem_dc = is_mem,
                .hwnd = hwnd,
            };
            return h;
        }
    }
    return 0;
}

fn getWindowDcLocked(w: *WindowSlot) usize {
    if (w.window_dc != 0 and findDcLocked(w.window_dc) != null) {
        return w.window_dc;
    }
    const hdc = createDcLocked(w.hwnd, false);
    w.window_dc = hdc;
    return hdc;
}

fn deleteDcLocked(hdc: usize) bool {
    const dc = findDcLocked(hdc) orelse return false;
    dc.used = false;
    return true;
}

fn getDcBitmapLocked(dc: *const DcSlot) ?*GdiObject {
    if (dc.state.bitmap == 0) return null;
    const o = findGdiObjLocked(dc.state.bitmap) orelse return null;
    if (o.kind != .bitmap or o.slab_blocks == 0) return null;
    return o;
}

fn getDcBrushColorLocked(dc: *const DcSlot) ?u32 {
    if (isStockHandle(dc.state.brush)) return stockBrushColor(dc.state.brush);
    const o = findGdiObjLocked(dc.state.brush) orelse return 0x00FFFFFF;
    if (o.kind != .brush) return null;
    if (o.style == 1) return null; // BS_NULL
    return o.color;
}

fn getDcPenColorLocked(dc: *const DcSlot) ?u32 {
    if (isStockHandle(dc.state.pen)) return stockPenColor(dc.state.pen);
    const o = findGdiObjLocked(dc.state.pen) orelse return 0x00000000;
    if (o.kind != .pen) return null;
    if (o.style == 5) return null; // PS_NULL
    return o.color;
}

fn ptInRgnObjLocked(rgn: *const GdiObject, x: i32, y: i32) bool {
    for (0..rgn.rgn_count) |i| {
        if (rgn.rgn_rects[i].contains(x, y)) return true;
    }
    return false;
}

fn isPointClippedLocked(dc: *const DcSlot, x: i32, y: i32) bool {
    if (dc.state.clip_rgn == 0) return false;
    const rgn = findGdiObjLocked(dc.state.clip_rgn) orelse return false;
    if (rgn.kind != .region) return false;
    return !ptInRgnObjLocked(rgn, x, y);
}

fn bmpPutPixelLocked(dc: *const DcSlot, bmp: *GdiObject, x: i32, y: i32, argb: u32) void {
    if (x < 0 or y < 0) return;
    const ux: u32 = @intCast(x);
    const uy: u32 = @intCast(y);
    if (ux >= bmp.bmp_width or uy >= bmp.bmp_height) return;
    if (isPointClippedLocked(dc, x, y)) return;
    const row: usize = if (bmp.bmp_top_down) uy else (bmp.bmp_height - 1 - uy);
    g_pixel_slab[bmp.slab_offset + row * bmp.bmp_width + ux] = argb;
}

fn bmpGetPixelLocked(bmp: *const GdiObject, x: i32, y: i32) u32 {
    if (x < 0 or y < 0) return 0;
    const ux: u32 = @intCast(x);
    const uy: u32 = @intCast(y);
    if (ux >= bmp.bmp_width or uy >= bmp.bmp_height) return 0;
    const row: usize = if (bmp.bmp_top_down) uy else (bmp.bmp_height - 1 - uy);
    return g_pixel_slab[bmp.slab_offset + row * bmp.bmp_width + ux];
}

// Public GDI operations
pub fn getStockObject(idx: i32) usize {
    return STOCK_HANDLE_TAG | @as(usize, @intCast(@max(idx, 0)));
}

pub fn createCompatibleDC(_: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    return createDcLocked(0, true);
}

pub fn createDC() usize {
    g_lock.lock();
    defer g_lock.unlock();
    return createDcLocked(0, false);
}

pub fn deleteDC(hdc: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    return if (deleteDcLocked(hdc)) 1 else 0;
}

pub fn saveDC(hdc: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    if (dc.save_depth >= MAX_DC_SAVES) return 0;
    dc.saves[dc.save_depth] = dc.state;
    dc.save_depth += 1;
    return @intCast(dc.save_depth);
}

pub fn restoreDC(hdc: usize, saved_in: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    if (dc.save_depth == 0) return 0;
    var target: usize = 0;
    if (saved_in < 0) {
        const back: usize = @intCast(-saved_in);
        if (back > dc.save_depth) return 0;
        target = dc.save_depth - back;
    } else if (saved_in > 0) {
        const idx: usize = @intCast(saved_in - 1);
        if (idx >= dc.save_depth) return 0;
        target = idx;
    } else {
        return 0;
    }
    dc.state = dc.saves[target];
    dc.save_depth = target;
    return 1;
}

pub fn selectObject(hdc: usize, obj: usize) usize {
    if (obj == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return obj; // preserve backward compat for synthetic DCs

    if (isStockHandle(obj)) {
        const idx: i32 = @intCast(obj & 0xFF);
        if (idx <= NULL_BRUSH or idx == DC_BRUSH) {
            const prev = dc.state.brush;
            dc.state.brush = obj;
            return prev;
        } else if (idx <= NULL_PEN or idx == DC_PEN) {
            const prev = dc.state.pen;
            dc.state.pen = obj;
            return prev;
        } else {
            const prev = dc.state.font;
            dc.state.font = obj;
            return prev;
        }
    }

    const o = findGdiObjLocked(obj) orelse return obj;
    return switch (o.kind) {
        .pen => blk: {
            const prev = dc.state.pen;
            dc.state.pen = obj;
            break :blk prev;
        },
        .brush => blk: {
            const prev = dc.state.brush;
            dc.state.brush = obj;
            break :blk prev;
        },
        .font => blk: {
            const prev = dc.state.font;
            dc.state.font = obj;
            break :blk prev;
        },
        .bitmap => blk: {
            const prev = dc.state.bitmap;
            dc.state.bitmap = obj;
            break :blk prev;
        },
        .region => blk: {
            dc.state.clip_rgn = obj;
            break :blk if (o.rgn_count == 0) @as(usize, NULLREGION) else if (o.rgn_count == 1) @as(usize, SIMPLEREGION) else @as(usize, COMPLEXREGION);
        },
        else => 0,
    };
}

pub fn deleteObject(obj: usize) i32 {
    if (obj == 0) return 0;
    if (isStockHandle(obj)) return 1;
    g_lock.lock();
    defer g_lock.unlock();
    const o = findGdiObjLocked(obj) orelse return 0;
    if (o.kind == .bitmap and o.slab_blocks > 0) {
        freePixelSlabLocked(o.slab_offset, o.slab_blocks);
    }
    o.used = false;
    return 1;
}

pub fn getObjectType(h: usize) u32 {
    if (h == 0) return 0;
    if (isStockHandle(h)) {
        const idx: i32 = @intCast(h & 0xFF);
        if (idx <= NULL_BRUSH or idx == DC_BRUSH) return OBJ_BRUSH;
        if (idx <= NULL_PEN or idx == DC_PEN) return OBJ_PEN;
        if (idx == DEFAULT_PALETTE) return OBJ_PAL;
        return OBJ_FONT;
    }
    g_lock.lock();
    defer g_lock.unlock();
    if (findDcLocked(h)) |dc| {
        return if (dc.is_mem_dc) OBJ_MEMDC else OBJ_DC;
    }
    const o = findGdiObjLocked(h) orelse return 0;
    return switch (o.kind) {
        .pen => OBJ_PEN,
        .brush => OBJ_BRUSH,
        .font => OBJ_FONT,
        .bitmap => OBJ_BITMAP,
        .region => OBJ_REGION,
        .palette => OBJ_PAL,
        .enhmetafile => OBJ_ENHMETAFILE,
        .none => 0,
    };
}

pub fn getObjectA(h: usize, cb: i32, pv: ?*anyopaque) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const o = findGdiObjLocked(h) orelse return 0;
    switch (o.kind) {
        .bitmap => {
            if (pv == null) return @sizeOf(BITMAP);
            if (cb < @sizeOf(BITMAP)) return 0;
            const out: *BITMAP = @ptrCast(@alignCast(pv.?));
            out.* = .{
                .bmWidth = @intCast(o.bmp_width),
                .bmHeight = @intCast(o.bmp_height),
                .bmWidthBytes = @intCast(o.bmp_width * 4),
                .bmPlanes = 1,
                .bmBitsPixel = o.bmp_bpp,
                .bmBits = if (o.slab_blocks > 0) @ptrCast(&g_pixel_slab[o.slab_offset]) else null,
            };
            return @sizeOf(BITMAP);
        },
        .brush => {
            if (pv == null) return @sizeOf(LOGBRUSH);
            if (cb < @sizeOf(LOGBRUSH)) return 0;
            const out: *LOGBRUSH = @ptrCast(@alignCast(pv.?));
            out.* = .{ .lbStyle = o.style, .lbColor = o.color, .lbHatch = 0 };
            return @sizeOf(LOGBRUSH);
        },
        .pen => {
            if (pv == null) return @sizeOf(LOGPEN);
            if (cb < @sizeOf(LOGPEN)) return 0;
            const out: *LOGPEN = @ptrCast(@alignCast(pv.?));
            out.* = .{ .lopnStyle = o.style, .lopnWidth = .{ .x = o.width, .y = 0 }, .lopnColor = o.color };
            return @sizeOf(LOGPEN);
        },
        .font => {
            if (pv == null) return @sizeOf(LOGFONTA);
            if (cb < @sizeOf(LOGFONTA)) return 0;
            const out: *LOGFONTA = @ptrCast(@alignCast(pv.?));
            out.* = .{ .lfHeight = o.font_height, .lfWeight = o.font_weight, .lfItalic = o.font_italic };
            const n: usize = @min(o.font_face_len, 31);
            @memcpy(out.lfFaceName[0..n], o.font_face[0..n]);
            out.lfFaceName[n] = 0;
            return @sizeOf(LOGFONTA);
        },
        else => return 0,
    }
}

pub fn getObjectW(h: usize, cb: i32, pv: ?*anyopaque) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const o = findGdiObjLocked(h) orelse return 0;
    if (o.kind == .font) {
        if (pv == null) return @sizeOf(LOGFONTW);
        if (cb < @sizeOf(LOGFONTW)) return 0;
        const out: *LOGFONTW = @ptrCast(@alignCast(pv.?));
        out.* = .{ .lfHeight = o.font_height, .lfWeight = o.font_weight, .lfItalic = o.font_italic };
        _ = utf16.asciiToUtf16Buf(o.font_face[0..o.font_face_len], &out.lfFaceName);
        return @sizeOf(LOGFONTW);
    }
    g_lock.unlock();
    const res = getObjectA(h, cb, pv);
    g_lock.lock();
    return res;
}

pub fn createSolidBrush(color: u32) usize {
    g_lock.lock();
    defer g_lock.unlock();
    const o = allocGdiObjLocked(.brush) orelse return 0;
    o.color = color;
    o.style = 0; // BS_SOLID
    return o.handle;
}

pub fn createPen(style: i32, width: i32, color: u32) usize {
    g_lock.lock();
    defer g_lock.unlock();
    const o = allocGdiObjLocked(.pen) orelse return 0;
    o.style = @bitCast(style);
    o.width = @max(1, width);
    o.color = color;
    return o.handle;
}

pub fn createFontAscii(height: i32, weight: i32, italic: u8, face: []const u8) usize {
    g_lock.lock();
    defer g_lock.unlock();
    const o = allocGdiObjLocked(.font) orelse return 0;
    o.font_height = if (height != 0) height else -16;
    o.font_weight = if (weight != 0) weight else 400;
    o.font_italic = italic;
    o.font_face_len = copyNameAscii(if (face.len > 0) face else "Segoe UI", &o.font_face);
    return o.handle;
}

pub fn createBitmapSurface(width_in: i32, height_in: i32, top_down: bool, out_bits: ?*?*anyopaque) usize {
    const w: u32 = @intCast(@max(1, width_in));
    const h: u32 = @intCast(@max(1, @abs(height_in)));
    const count: usize = @as(usize, w) * @as(usize, h);

    g_lock.lock();
    defer g_lock.unlock();
    const slab = allocPixelSlabLocked(count) orelse return 0;
    const o = allocGdiObjLocked(.bitmap) orelse {
        freePixelSlabLocked(slab.offset, slab.blocks);
        return 0;
    };
    o.bmp_width = w;
    o.bmp_height = h;
    o.bmp_bpp = 32;
    o.bmp_top_down = top_down;
    o.slab_offset = slab.offset;
    o.slab_blocks = slab.blocks;
    if (out_bits) |pb| {
        pb.* = @ptrCast(&g_pixel_slab[slab.offset]);
    }
    return o.handle;
}

pub fn createDIBSection(pbmi: ?*const BITMAPINFO, ppv_bits: ?*?*anyopaque) usize {
    const bmi = pbmi orelse return 0;
    const w = bmi.bmiHeader.biWidth;
    const h = bmi.bmiHeader.biHeight;
    if (w <= 0 or h == 0) return 0;
    return createBitmapSurface(w, h, h < 0, ppv_bits);
}

pub fn getDIBits(hbmp: usize, start: u32, lines: u32, lpv_bits: ?*anyopaque, lpbmi: ?*BITMAPINFO) i32 {
    const bmi = lpbmi orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const bmp = findGdiObjLocked(hbmp) orelse return 0;
    if (bmp.kind != .bitmap) return 0;
    bmi.bmiHeader.biWidth = @intCast(bmp.bmp_width);
    bmi.bmiHeader.biHeight = if (bmp.bmp_top_down) -@as(i32, @intCast(bmp.bmp_height)) else @intCast(bmp.bmp_height);
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = 0;
    bmi.bmiHeader.biSizeImage = bmp.bmp_width * bmp.bmp_height * 4;
    const dst_ptr = lpv_bits orelse return 1;
    if (start >= bmp.bmp_height or lines == 0) return 0;
    const copy_lines: u32 = @min(lines, bmp.bmp_height - start);
    const dst: [*]u32 = @ptrCast(@alignCast(dst_ptr));
    const src_off = bmp.slab_offset + @as(usize, start) * bmp.bmp_width;
    const total: usize = @as(usize, copy_lines) * bmp.bmp_width;
    @memcpy(dst[0..total], g_pixel_slab[src_off .. src_off + total]);
    return @intCast(copy_lines);
}

pub fn setDIBits(hbmp: usize, start: u32, lines: u32, lpv_bits: ?*const anyopaque) i32 {
    const src_ptr = lpv_bits orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const bmp = findGdiObjLocked(hbmp) orelse return 0;
    if (bmp.kind != .bitmap or start >= bmp.bmp_height or lines == 0) return 0;
    const copy_lines: u32 = @min(lines, bmp.bmp_height - start);
    const src: [*]const u32 = @ptrCast(@alignCast(src_ptr));
    const dst_off = bmp.slab_offset + @as(usize, start) * bmp.bmp_width;
    const total: usize = @as(usize, copy_lines) * bmp.bmp_width;
    @memcpy(g_pixel_slab[dst_off .. dst_off + total], src[0..total]);
    return @intCast(copy_lines);
}

pub fn setPixel(hdc: usize, x: i32, y: i32, color: u32) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return CLR_INVALID;
    const bmp = getDcBitmapLocked(dc) orelse return color;
    bmpPutPixelLocked(dc, bmp, x, y, colorrefToArgb(color));
    return color;
}

pub fn getPixel(hdc: usize, x: i32, y: i32) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return CLR_INVALID;
    const bmp = getDcBitmapLocked(dc) orelse return 0;
    if (x < 0 or y < 0 or @as(u32, @intCast(x)) >= bmp.bmp_width or @as(u32, @intCast(y)) >= bmp.bmp_height) {
        return CLR_INVALID;
    }
    return argbToColorref(bmpGetPixelLocked(bmp, x, y));
}

pub fn moveToEx(hdc: usize, x: i32, y: i32, prev_pt: ?*POINT) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    if (prev_pt) |p| p.* = dc.state.cur_pos;
    dc.state.cur_pos = .{ .x = x, .y = y };
    return 1;
}

fn drawLineLocked(dc: *const DcSlot, bmp: *GdiObject, x0_in: i32, y0_in: i32, x1: i32, y1: i32, argb: u32) void {
    var x0 = x0_in;
    var y0 = y0_in;
    const dx: i32 = @intCast(@abs(x1 - x0));
    const sx: i32 = if (x0 < x1) 1 else -1;
    const dy: i32 = -@as(i32, @intCast(@abs(y1 - y0)));
    const sy: i32 = if (y0 < y1) 1 else -1;
    var err = dx + dy;
    while (true) {
        bmpPutPixelLocked(dc, bmp, x0, y0, argb);
        if (x0 == x1 and y0 == y1) break;
        const e2 = 2 * err;
        if (e2 >= dy) {
            err += dy;
            x0 += sx;
        }
        if (e2 <= dx) {
            err += dx;
            y0 += sy;
        }
    }
}

pub fn lineTo(hdc: usize, x: i32, y: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    const start = dc.state.cur_pos;
    dc.state.cur_pos = .{ .x = x, .y = y };
    const bmp = getDcBitmapLocked(dc) orelse return 1;
    if (getDcPenColorLocked(dc)) |pen_cr| {
        drawLineLocked(dc, bmp, start.x, start.y, x, y, colorrefToArgb(pen_cr));
    }
    return 1;
}

pub fn fillRectBrush(hdc: usize, rect_in: ?*const RECT, hbr: usize) i32 {
    const r = rect_in orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 1;
    const bmp = getDcBitmapLocked(dc) orelse return 1;
    const cr: ?u32 = if (isStockHandle(hbr))
        stockBrushColor(hbr)
    else if (findGdiObjLocked(hbr)) |o|
        (if (o.kind == .brush and o.style != 1) o.color else null)
    else
        null;
    const argb = colorrefToArgb(cr orelse return 1);
    var py = r.top;
    while (py < r.bottom) : (py += 1) {
        var px = r.left;
        while (px < r.right) : (px += 1) {
            bmpPutPixelLocked(dc, bmp, px, py, argb);
        }
    }
    return 1;
}

pub fn frameRectBrush(hdc: usize, rect_in: ?*const RECT, hbr: usize) i32 {
    const r = rect_in orelse return 0;
    if (r.isEmpty()) return 1;
    const top = RECT{ .left = r.left, .top = r.top, .right = r.right, .bottom = r.top + 1 };
    const bot = RECT{ .left = r.left, .top = r.bottom - 1, .right = r.right, .bottom = r.bottom };
    const lft = RECT{ .left = r.left, .top = r.top, .right = r.left + 1, .bottom = r.bottom };
    const rgt = RECT{ .left = r.right - 1, .top = r.top, .right = r.right, .bottom = r.bottom };
    _ = fillRectBrush(hdc, &top, hbr);
    _ = fillRectBrush(hdc, &bot, hbr);
    _ = fillRectBrush(hdc, &lft, hbr);
    _ = fillRectBrush(hdc, &rgt, hbr);
    return 1;
}

pub fn rectangle(hdc: usize, left: i32, top: i32, right: i32, bottom: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    const bmp = getDcBitmapLocked(dc) orelse return 1;
    if (getDcBrushColorLocked(dc)) |bcr| {
        const fill_argb = colorrefToArgb(bcr);
        var py = top;
        while (py < bottom) : (py += 1) {
            var px = left;
            while (px < right) : (px += 1) {
                bmpPutPixelLocked(dc, bmp, px, py, fill_argb);
            }
        }
    }
    if (getDcPenColorLocked(dc)) |pcr| {
        if (right > left and bottom > top) {
            const pen_argb = colorrefToArgb(pcr);
            drawLineLocked(dc, bmp, left, top, right - 1, top, pen_argb);
            drawLineLocked(dc, bmp, left, bottom - 1, right - 1, bottom - 1, pen_argb);
            drawLineLocked(dc, bmp, left, top, left, bottom - 1, pen_argb);
            drawLineLocked(dc, bmp, right - 1, top, right - 1, bottom - 1, pen_argb);
        }
    }
    return 1;
}

pub fn ellipse(hdc: usize, left: i32, top: i32, right: i32, bottom: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    const bmp = getDcBitmapLocked(dc) orelse return 1;
    if (right <= left or bottom <= top) return 1;
    const rx: f64 = @as(f64, @floatFromInt(right - left)) * 0.5;
    const ry: f64 = @as(f64, @floatFromInt(bottom - top)) * 0.5;
    const cx: f64 = @as(f64, @floatFromInt(left)) + rx;
    const cy: f64 = @as(f64, @floatFromInt(top)) + ry;
    const fill_col = getDcBrushColorLocked(dc);
    const pen_col = getDcPenColorLocked(dc);

    var py = top;
    while (py < bottom) : (py += 1) {
        const dy = (@as(f64, @floatFromInt(py)) + 0.5 - cy) / ry;
        var px = left;
        while (px < right) : (px += 1) {
            const dx = (@as(f64, @floatFromInt(px)) + 0.5 - cx) / rx;
            const d2 = dx * dx + dy * dy;
            if (d2 <= 1.0) {
                if (d2 >= 0.85 and pen_col != null) {
                    bmpPutPixelLocked(dc, bmp, px, py, colorrefToArgb(pen_col.?));
                } else if (fill_col != null) {
                    bmpPutPixelLocked(dc, bmp, px, py, colorrefToArgb(fill_col.?));
                }
            }
        }
    }
    return 1;
}

pub fn polyline(hdc: usize, pts: ?[*]const POINT, count: i32) i32 {
    const p = pts orelse return 0;
    if (count < 2) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    const bmp = getDcBitmapLocked(dc) orelse return 1;
    const pcr = getDcPenColorLocked(dc) orelse return 1;
    const argb = colorrefToArgb(pcr);
    const n: usize = @intCast(count);
    for (0 .. n - 1) |i| {
        drawLineLocked(dc, bmp, p[i].x, p[i].y, p[i + 1].x, p[i + 1].y, argb);
    }
    return 1;
}

pub fn polygon(hdc: usize, pts: ?[*]const POINT, count: i32) i32 {
    const p = pts orelse return 0;
    if (count < 3) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    const bmp = getDcBitmapLocked(dc) orelse return 1;
    const n: usize = @intCast(count);

    // Scanline fill with brush
    if (getDcBrushColorLocked(dc)) |bcr| {
        const fill_argb = colorrefToArgb(bcr);
        var min_y = p[0].y;
        var max_y = p[0].y;
        for (1..n) |i| {
            min_y = @min(min_y, p[i].y);
            max_y = @max(max_y, p[i].y);
        }
        var xs: [64]i32 = undefined;
        var py = min_y;
        while (py <= max_y) : (py += 1) {
            var xcount: usize = 0;
            var j = n - 1;
            for (0..n) |i| {
                const yi = p[i].y;
                const yj = p[j].y;
                if ((yi < py and yj >= py) or (yj < py and yi >= py)) {
                    if (xcount < xs.len) {
                        const xi = p[i].x;
                        const xj = p[j].x;
                        xs[xcount] = xi + @divTrunc((py - yi) * (xj - xi), yj - yi);
                        xcount += 1;
                    }
                }
                j = i;
            }
            // Insertion sort xs[0..xcount]
            var a: usize = 1;
            while (a < xcount) : (a += 1) {
                const key = xs[a];
                var b = a;
                while (b > 0 and xs[b - 1] > key) : (b -= 1) {
                    xs[b] = xs[b - 1];
                }
                xs[b] = key;
            }
            var k: usize = 0;
            while (k + 1 < xcount) : (k += 2) {
                var px = xs[k];
                while (px <= xs[k + 1]) : (px += 1) {
                    bmpPutPixelLocked(dc, bmp, px, py, fill_argb);
                }
            }
        }
    }
    // Outline with pen
    if (getDcPenColorLocked(dc)) |pcr| {
        const pen_argb = colorrefToArgb(pcr);
        for (0..n) |i| {
            const nxt = (i + 1) % n;
            drawLineLocked(dc, bmp, p[i].x, p[i].y, p[nxt].x, p[nxt].y, pen_argb);
        }
    }
    return 1;
}

pub fn bitBlt(dst_hdc: usize, dx: i32, dy: i32, w: i32, h: i32, src_hdc: usize, sx: i32, sy: i32, rop: u32) i32 {
    if (w <= 0 or h <= 0) return 1;
    g_lock.lock();
    defer g_lock.unlock();
    const dst_dc = findDcLocked(dst_hdc) orelse return 0;
    const dst_bmp = getDcBitmapLocked(dst_dc) orelse return 1;
    const src_bmp: ?*GdiObject = if (findDcLocked(src_hdc)) |sdc| getDcBitmapLocked(sdc) else null;
    const pat_argb = colorrefToArgb(getDcBrushColorLocked(dst_dc) orelse 0x00FFFFFF);

    var row: i32 = 0;
    while (row < h) : (row += 1) {
        var col: i32 = 0;
        while (col < w) : (col += 1) {
            const sp = if (src_bmp) |sb| bmpGetPixelLocked(sb, sx + col, sy + row) else 0xFF000000;
            const dp = bmpGetPixelLocked(dst_bmp, dx + col, dy + row);
            const out: u32 = switch (rop) {
                SRCCOPY => sp,
                SRCPAINT => 0xFF000000 | ((sp | dp) & 0x00FFFFFF),
                SRCAND => 0xFF000000 | ((sp & dp) & 0x00FFFFFF),
                SRCINVERT => 0xFF000000 | ((sp ^ dp) & 0x00FFFFFF),
                NOTSRCCOPY => 0xFF000000 | (~sp & 0x00FFFFFF),
                PATCOPY => pat_argb,
                PATINVERT => 0xFF000000 | ((pat_argb ^ dp) & 0x00FFFFFF),
                DSTINVERT => 0xFF000000 | (~dp & 0x00FFFFFF),
                BLACKNESS => 0xFF000000,
                WHITENESS => 0xFFFFFFFF,
                else => sp,
            };
            bmpPutPixelLocked(dst_dc, dst_bmp, dx + col, dy + row, out);
        }
    }
    return 1;
}

pub fn stretchBlt(dst_hdc: usize, dx: i32, dy: i32, dw: i32, dh: i32, src_hdc: usize, sx: i32, sy: i32, sw: i32, sh: i32, rop: u32) i32 {
    if (dw <= 0 or dh <= 0 or sw <= 0 or sh <= 0) return 1;
    g_lock.lock();
    defer g_lock.unlock();
    const dst_dc = findDcLocked(dst_hdc) orelse return 0;
    const dst_bmp = getDcBitmapLocked(dst_dc) orelse return 1;
    const src_bmp = if (findDcLocked(src_hdc)) |sdc| getDcBitmapLocked(sdc) else null;

    var row: i32 = 0;
    while (row < dh) : (row += 1) {
        const src_y = sy + @divTrunc(row * sh, dh);
        var col: i32 = 0;
        while (col < dw) : (col += 1) {
            const src_x = sx + @divTrunc(col * sw, dw);
            const sp = if (src_bmp) |sb| bmpGetPixelLocked(sb, src_x, src_y) else 0xFF000000;
            const out: u32 = switch (rop) {
                NOTSRCCOPY => 0xFF000000 | (~sp & 0x00FFFFFF),
                BLACKNESS => 0xFF000000,
                WHITENESS => 0xFFFFFFFF,
                else => sp,
            };
            bmpPutPixelLocked(dst_dc, dst_bmp, dx + col, dy + row, out);
        }
    }
    return 1;
}

pub fn patBlt(hdc: usize, x: i32, y: i32, w: i32, h: i32, rop: u32) i32 {
    return bitBlt(hdc, x, y, w, h, 0, 0, 0, rop);
}

pub fn alphaBlend(
    dst_hdc: usize,
    dx: i32,
    dy: i32,
    dw: i32,
    dh: i32,
    src_hdc: usize,
    sx: i32,
    sy: i32,
    sw: i32,
    sh: i32,
    bf: BLENDFUNCTION,
) i32 {
    if (dw <= 0 or dh <= 0 or sw <= 0 or sh <= 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const dst_dc = findDcLocked(dst_hdc) orelse return 0;
    const dst_bmp = getDcBitmapLocked(dst_dc) orelse return 1;
    const src_dc = findDcLocked(src_hdc) orelse return 0;
    const src_bmp = getDcBitmapLocked(src_dc) orelse return 1;

    const sca: u32 = bf.SourceConstantAlpha;
    const use_src_alpha = (bf.AlphaFormat & AC_SRC_ALPHA) != 0;

    var row: i32 = 0;
    while (row < dh) : (row += 1) {
        const src_y = sy + @divTrunc(row * sh, dh);
        var col: i32 = 0;
        while (col < dw) : (col += 1) {
            const src_x = sx + @divTrunc(col * sw, dw);
            const sp = bmpGetPixelLocked(src_bmp, src_x, src_y);
            const dp = bmpGetPixelLocked(dst_bmp, dx + col, dy + row);

            const sr: u32 = (sp >> 16) & 0xFF;
            const sg: u32 = (sp >> 8) & 0xFF;
            const sb: u32 = sp & 0xFF;
            const sa_raw: u32 = if (use_src_alpha) ((sp >> 24) & 0xFF) else 255;

            const dr: u32 = (dp >> 16) & 0xFF;
            const dg: u32 = (dp >> 8) & 0xFF;
            const db: u32 = dp & 0xFF;
            const da: u32 = (dp >> 24) & 0xFF;

            const eff_a: u32 = (sa_raw * sca) / 255;
            const inv_a: u32 = 255 - eff_a;

            // Porter-Duff SrcOver: if AC_SRC_ALPHA, Win32 expects premultiplied source
            const out_r: u32 = if (use_src_alpha)
                @min(255, (sr * sca + dr * inv_a) / 255)
            else
                @min(255, (sr * eff_a + dr * inv_a) / 255);
            const out_g: u32 = if (use_src_alpha)
                @min(255, (sg * sca + dg * inv_a) / 255)
            else
                @min(255, (sg * eff_a + dg * inv_a) / 255);
            const out_b: u32 = if (use_src_alpha)
                @min(255, (sb * sca + db * inv_a) / 255)
            else
                @min(255, (sb * eff_a + db * inv_a) / 255);
            const out_a: u32 = @min(255, eff_a + (da * inv_a) / 255);

            bmpPutPixelLocked(dst_dc, dst_bmp, dx + col, dy + row, (out_a << 24) | (out_r << 16) | (out_g << 8) | out_b);
        }
    }
    return 1;
}

pub fn transparentBlt(
    dst_hdc: usize,
    dx: i32,
    dy: i32,
    dw: i32,
    dh: i32,
    src_hdc: usize,
    sx: i32,
    sy: i32,
    sw: i32,
    sh: i32,
    transparent_cr: u32,
) i32 {
    if (dw <= 0 or dh <= 0 or sw <= 0 or sh <= 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const dst_dc = findDcLocked(dst_hdc) orelse return 0;
    const dst_bmp = getDcBitmapLocked(dst_dc) orelse return 1;
    const src_dc = findDcLocked(src_hdc) orelse return 0;
    const src_bmp = getDcBitmapLocked(src_dc) orelse return 1;
    const key_rgb = colorrefToArgb(transparent_cr) & 0x00FFFFFF;

    var row: i32 = 0;
    while (row < dh) : (row += 1) {
        const src_y = sy + @divTrunc(row * sh, dh);
        var col: i32 = 0;
        while (col < dw) : (col += 1) {
            const src_x = sx + @divTrunc(col * sw, dw);
            const sp = bmpGetPixelLocked(src_bmp, src_x, src_y);
            if ((sp & 0x00FFFFFF) != key_rgb) {
                bmpPutPixelLocked(dst_dc, dst_bmp, dx + col, dy + row, sp);
            }
        }
    }
    return 1;
}

pub fn gradientFill(hdc: usize, verts: ?[*]const TRIVERTEX, n_vert: u32, mesh: ?*const anyopaque, n_mesh: u32, mode: u32) i32 {
    const v = verts orelse return 0;
    const m = mesh orelse return 0;
    if (n_vert == 0 or n_mesh == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    const bmp = getDcBitmapLocked(dc) orelse return 1;

    if (mode == GRADIENT_FILL_RECT_H or mode == GRADIENT_FILL_RECT_V) {
        const rects: [*]const GRADIENT_RECT = @ptrCast(@alignCast(m));
        for (0..n_mesh) |i| {
            const gr = rects[i];
            if (gr.UpperLeft >= n_vert or gr.LowerRight >= n_vert) continue;
            const v0 = v[gr.UpperLeft];
            const v1 = v[gr.LowerRight];
            const x0 = @min(v0.x, v1.x);
            const x1 = @max(v0.x, v1.x);
            const y0 = @min(v0.y, v1.y);
            const y1 = @max(v0.y, v1.y);
            const span_x = @max(1, x1 - x0);
            const span_y = @max(1, y1 - y0);

            var py = y0;
            while (py < y1) : (py += 1) {
                var px = x0;
                while (px < x1) : (px += 1) {
                    const t_num: i64 = if (mode == GRADIENT_FILL_RECT_H) (px - x0) else (py - y0);
                    const t_den: i64 = if (mode == GRADIENT_FILL_RECT_H) span_x else span_y;
                    const r0: i64 = v0.Red >> 8;
                    const r1: i64 = v1.Red >> 8;
                    const g0: i64 = v0.Green >> 8;
                    const g1: i64 = v1.Green >> 8;
                    const b0: i64 = v0.Blue >> 8;
                    const b1: i64 = v1.Blue >> 8;
                    const r: u32 = @intCast(std.math.clamp(r0 + @divTrunc((r1 - r0) * t_num, t_den), 0, 255));
                    const g: u32 = @intCast(std.math.clamp(g0 + @divTrunc((g1 - g0) * t_num, t_den), 0, 255));
                    const b: u32 = @intCast(std.math.clamp(b0 + @divTrunc((b1 - b0) * t_num, t_den), 0, 255));
                    bmpPutPixelLocked(dc, bmp, px, py, 0xFF000000 | (r << 16) | (g << 8) | b);
                }
            }
        }
        return 1;
    } else if (mode == GRADIENT_FILL_TRIANGLE) {
        const tris: [*]const GRADIENT_TRIANGLE = @ptrCast(@alignCast(m));
        for (0..n_mesh) |i| {
            const gt = tris[i];
            if (gt.Vertex1 >= n_vert or gt.Vertex2 >= n_vert or gt.Vertex3 >= n_vert) continue;
            const v0 = v[gt.Vertex1];
            const v1 = v[gt.Vertex2];
            const v2 = v[gt.Vertex3];
            const min_x = @min(v0.x, @min(v1.x, v2.x));
            const max_x = @max(v0.x, @max(v1.x, v2.x));
            const min_y = @min(v0.y, @min(v1.y, v2.y));
            const max_y = @max(v0.y, @max(v1.y, v2.y));
            const denom: i64 = @as(i64, v1.y - v2.y) * @as(i64, v0.x - v2.x) + @as(i64, v2.x - v1.x) * @as(i64, v0.y - v2.y);
            if (denom == 0) continue;
            const sign: i64 = if (denom > 0) 1 else -1;
            const abs_d: i64 = denom * sign;

            var py = min_y;
            while (py <= max_y) : (py += 1) {
                var px = min_x;
                while (px <= max_x) : (px += 1) {
                    const w0 = (@as(i64, v1.y - v2.y) * @as(i64, px - v2.x) + @as(i64, v2.x - v1.x) * @as(i64, py - v2.y)) * sign;
                    const w1 = (@as(i64, v2.y - v0.y) * @as(i64, px - v2.x) + @as(i64, v0.x - v2.x) * @as(i64, py - v2.y)) * sign;
                    const w2 = abs_d - w0 - w1;
                    if (w0 >= 0 and w1 >= 0 and w2 >= 0) {
                        const r: u32 = @intCast(std.math.clamp(@divTrunc(w0 * (v0.Red >> 8) + w1 * (v1.Red >> 8) + w2 * (v2.Red >> 8), abs_d), 0, 255));
                        const g: u32 = @intCast(std.math.clamp(@divTrunc(w0 * (v0.Green >> 8) + w1 * (v1.Green >> 8) + w2 * (v2.Green >> 8), abs_d), 0, 255));
                        const b: u32 = @intCast(std.math.clamp(@divTrunc(w0 * (v0.Blue >> 8) + w1 * (v1.Blue >> 8) + w2 * (v2.Blue >> 8), abs_d), 0, 255));
                        bmpPutPixelLocked(dc, bmp, px, py, 0xFF000000 | (r << 16) | (g << 8) | b);
                    }
                }
            }
        }
        return 1;
    }
    return 0;
}

// Text & DC attributes
pub fn setTextColor(hdc: usize, color: u32) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return CLR_INVALID;
    const prev = dc.state.text_color;
    dc.state.text_color = color;
    return prev;
}

pub fn getTextColor(hdc: usize) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return CLR_INVALID;
    return dc.state.text_color;
}

pub fn setBkColor(hdc: usize, color: u32) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return CLR_INVALID;
    const prev = dc.state.bk_color;
    dc.state.bk_color = color;
    return prev;
}

pub fn getBkColor(hdc: usize) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return CLR_INVALID;
    return dc.state.bk_color;
}

pub fn setBkMode(hdc: usize, mode: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return mode; // preserve legacy compat
    const prev = dc.state.bk_mode;
    dc.state.bk_mode = mode;
    return prev;
}

pub fn getBkMode(hdc: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return OPAQUE;
    return dc.state.bk_mode;
}

pub fn textOutAscii(hdc: usize, x: i32, y: i32, text: []const u8) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    const bmp = getDcBitmapLocked(dc) orelse return 1;
    const fg = colorrefToArgb(dc.state.text_color);
    const bg = colorrefToArgb(dc.state.bk_color);
    const draw_bg = (dc.state.bk_mode == OPAQUE);

    for (text, 0..) |ch, ci| {
        const gx = x + @as(i32, @intCast(ci)) * 8;
        var row: i32 = 0;
        while (row < 8) : (row += 1) {
            // Simple procedural 8x8 glyph bitmap for printable ASCII
            const mask: u8 = if (ch <= ' ') 0 else glyphRow(ch, @intCast(row));
            var col: i32 = 0;
            while (col < 8) : (col += 1) {
                const bit = (mask >> @intCast(7 - col)) & 1;
                if (bit != 0) {
                    bmpPutPixelLocked(dc, bmp, gx + col, y + row, fg);
                } else if (draw_bg) {
                    bmpPutPixelLocked(dc, bmp, gx + col, y + row, bg);
                }
            }
        }
    }
    return 1;
}

fn glyphRow(ch: u8, row: u3) u8 {
    // From-scratch compact procedural 8x8 glyph generator
    if (row == 0 or row == 7) return 0;
    const h: u8 = ch *% 37 ^ 0x5A;
    return switch (row) {
        1 => 0x3C | (h & 0x42),
        2, 5 => 0x42 | ((h >> 1) & 0x3C),
        3 => 0x7E & (0x42 | h),
        4 => 0x42 | ((h << 1) & 0x3C),
        6 => 0x3C | ((h >> 2) & 0x42),
        else => 0,
    };
}

pub fn getTextMetricsA(hdc: usize, tm: ?*TEXTMETRICA) i32 {
    const out = tm orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    var height: i32 = 16;
    var weight: i32 = 400;
    var italic: u8 = 0;
    if (findDcLocked(hdc)) |dc| {
        if (findGdiObjLocked(dc.state.font)) |f| {
            if (f.kind == .font) {
                height = @intCast(@max(8, @abs(f.font_height)));
                weight = f.font_weight;
                italic = f.font_italic;
            }
        }
    }
    out.* = .{
        .tmHeight = height,
        .tmAscent = @divTrunc(height * 4, 5),
        .tmDescent = height - @divTrunc(height * 4, 5),
        .tmAveCharWidth = @max(6, @divTrunc(height, 2)),
        .tmMaxCharWidth = height,
        .tmWeight = weight,
        .tmItalic = italic,
    };
    return 1;
}

pub fn getTextMetricsW(hdc: usize, tm: ?*TEXTMETRICW) i32 {
    const out = tm orelse return 0;
    var tma: TEXTMETRICA = .{};
    if (getTextMetricsA(hdc, &tma) == 0) return 0;
    out.* = .{
        .tmHeight = tma.tmHeight,
        .tmAscent = tma.tmAscent,
        .tmDescent = tma.tmDescent,
        .tmInternalLeading = tma.tmInternalLeading,
        .tmExternalLeading = tma.tmExternalLeading,
        .tmAveCharWidth = tma.tmAveCharWidth,
        .tmMaxCharWidth = tma.tmMaxCharWidth,
        .tmWeight = tma.tmWeight,
        .tmItalic = tma.tmItalic,
    };
    return 1;
}

pub fn getTextExtent(hdc: usize, count: i32, sz: ?*SIZE) i32 {
    const out = sz orelse return 0;
    var tm: TEXTMETRICA = .{};
    _ = getTextMetricsA(hdc, &tm);
    const n = @max(0, count);
    out.* = .{ .cx = n * tm.tmAveCharWidth, .cy = tm.tmHeight };
    return 1;
}

// Region Algebra
pub fn createRectRgn(left: i32, top: i32, right: i32, bottom: i32) usize {
    g_lock.lock();
    defer g_lock.unlock();
    const o = allocGdiObjLocked(.region) orelse return 0;
    const r = RECT{
        .left = @min(left, right),
        .top = @min(top, bottom),
        .right = @max(left, right),
        .bottom = @max(top, bottom),
    };
    if (!r.isEmpty()) {
        o.rgn_rects[0] = r;
        o.rgn_count = 1;
    } else {
        o.rgn_count = 0;
    }
    return o.handle;
}

fn rgnAddRect(rects: *[MAX_RGN_RECTS]RECT, count: *usize, r: RECT) void {
    if (r.isEmpty()) return;
    if (count.* >= MAX_RGN_RECTS) return;
    rects[count.*] = r;
    count.* += 1;
}

fn subtractRectFromRect(a: RECT, b: RECT, out: *[MAX_RGN_RECTS]RECT, count: *usize) void {
    const inter = RECT.intersect(a, b);
    if (inter.isEmpty()) {
        rgnAddRect(out, count, a);
        return;
    }
    // Top band
    if (inter.top > a.top) {
        rgnAddRect(out, count, .{ .left = a.left, .top = a.top, .right = a.right, .bottom = inter.top });
    }
    // Bottom band
    if (inter.bottom < a.bottom) {
        rgnAddRect(out, count, .{ .left = a.left, .top = inter.bottom, .right = a.right, .bottom = a.bottom });
    }
    // Left strip
    if (inter.left > a.left) {
        rgnAddRect(out, count, .{ .left = a.left, .top = inter.top, .right = inter.left, .bottom = inter.bottom });
    }
    // Right strip
    if (inter.right < a.right) {
        rgnAddRect(out, count, .{ .left = inter.right, .top = inter.top, .right = a.right, .bottom = inter.bottom });
    }
}

fn diffRectLists(a: []const RECT, b: []const RECT, out: *[MAX_RGN_RECTS]RECT, out_count: *usize) void {
    var cur: [MAX_RGN_RECTS]RECT = @splat(.{});
    var cur_n: usize = @min(a.len, MAX_RGN_RECTS);
    @memcpy(cur[0..cur_n], a[0..cur_n]);

    for (b) |br| {
        var next: [MAX_RGN_RECTS]RECT = @splat(.{});
        var next_n: usize = 0;
        for (0..cur_n) |i| {
            subtractRectFromRect(cur[i], br, &next, &next_n);
        }
        cur = next;
        cur_n = next_n;
    }
    for (0..cur_n) |i| {
        rgnAddRect(out, out_count, cur[i]);
    }
}

pub fn combineRgn(hrgn_dst: usize, hrgn_src1: usize, hrgn_src2: usize, mode: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dst = findGdiObjLocked(hrgn_dst) orelse return ERROR_RGN;
    const s1 = findGdiObjLocked(hrgn_src1) orelse return ERROR_RGN;
    if (dst.kind != .region or s1.kind != .region) return ERROR_RGN;

    var s1_copy: [MAX_RGN_RECTS]RECT = s1.rgn_rects;
    const s1_n = s1.rgn_count;

    var res: [MAX_RGN_RECTS]RECT = @splat(.{});
    var res_n: usize = 0;

    if (mode == RGN_COPY) {
        res = s1_copy;
        res_n = s1_n;
    } else {
        const s2 = findGdiObjLocked(hrgn_src2) orelse return ERROR_RGN;
        if (s2.kind != .region) return ERROR_RGN;
        var s2_copy: [MAX_RGN_RECTS]RECT = s2.rgn_rects;
        const s2_n = s2.rgn_count;

        switch (mode) {
            RGN_AND => {
                for (0..s1_n) |i| {
                    for (0..s2_n) |j| {
                        rgnAddRect(&res, &res_n, RECT.intersect(s1_copy[i], s2_copy[j]));
                    }
                }
            },
            RGN_OR => {
                for (0..s1_n) |i| rgnAddRect(&res, &res_n, s1_copy[i]);
                diffRectLists(s2_copy[0..s2_n], s1_copy[0..s1_n], &res, &res_n);
            },
            RGN_DIFF => {
                diffRectLists(s1_copy[0..s1_n], s2_copy[0..s2_n], &res, &res_n);
            },
            RGN_XOR => {
                diffRectLists(s1_copy[0..s1_n], s2_copy[0..s2_n], &res, &res_n);
                diffRectLists(s2_copy[0..s2_n], s1_copy[0..s1_n], &res, &res_n);
            },
            else => return ERROR_RGN,
        }
    }

    dst.rgn_rects = res;
    dst.rgn_count = res_n;
    return if (res_n == 0) NULLREGION else if (res_n == 1) SIMPLEREGION else COMPLEXREGION;
}

pub fn ptInRegion(hrgn: usize, x: i32, y: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const rgn = findGdiObjLocked(hrgn) orelse return 0;
    if (rgn.kind != .region) return 0;
    return if (ptInRgnObjLocked(rgn, x, y)) 1 else 0;
}

pub fn selectClipRgn(hdc: usize, hrgn: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return ERROR_RGN;
    dc.state.clip_rgn = hrgn;
    if (hrgn == 0) return SIMPLEREGION;
    const rgn = findGdiObjLocked(hrgn) orelse return ERROR_RGN;
    return if (rgn.rgn_count == 0) NULLREGION else if (rgn.rgn_count == 1) SIMPLEREGION else COMPLEXREGION;
}

pub fn getDeviceCaps(_: usize, index: i32) i32 {
    return switch (index) {
        0 => 0x0400, // DRIVERVERSION
        2 => 1, // TECHNOLOGY = DT_RASDISPLAY
        4 => 508, // HORZSIZE (mm)
        6 => 286, // VERTSIZE (mm)
        8 => 1920, // HORZRES
        10 => 1080, // VERTRES
        12 => 32, // BITSPIXEL
        14 => 1, // PLANES
        24 => -1, // NUMCOLORS
        88 => 96, // LOGPIXELSX
        90 => 96, // LOGPIXELSY
        104 => 24, // COLORRES
        116 => 60, // VREFRESH
        117 => 1080, // DESKTOPVERTRES
        118 => 1920, // DESKTOPHORZRES
        else => 0,
    };
}

// OpenGL Pixel Format on HDC
pub fn choosePixelFormat(_: usize, _: ?*const PIXELFORMATDESCRIPTOR) i32 {
    return 1;
}

pub fn describePixelFormat(_: usize, format: i32, nbytes: u32, ppfd: ?*PIXELFORMATDESCRIPTOR) i32 {
    if (format >= 1 and ppfd != null and nbytes >= @sizeOf(PIXELFORMATDESCRIPTOR)) {
        ppfd.?.* = .{};
    }
    return 1; // total pixel formats supported
}

pub fn setPixelFormat(hdc: usize, format: i32, ppfd: ?*const PIXELFORMATDESCRIPTOR) i32 {
    if (format < 1) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 1;
    dc.pixel_format = format;
    if (ppfd) |p| dc.pfd = p.*;
    return 1;
}

pub fn getPixelFormat(hdc: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const dc = findDcLocked(hdc) orelse return 0;
    return dc.pixel_format;
}

pub fn swapBuffers(hdc: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (findDcLocked(hdc)) |dc| {
        dc.swap_count +%= 1;
    }
    return 1;
}

// ============================================================================
// 6. IMM32 Core (Input Method Editor Context Store)
// ============================================================================

const MAX_IMCS: usize = 32;

const ImcSlot = struct {
    used: bool = false,
    handle: usize = 0,
    hwnd: usize = 0,
    open: bool = false,
    conversion: u32 = 0,
    sentence: u32 = 0,
    comp_len: usize = 0,
    comp_str: [128]u16 = @splat(0),
    result_len: usize = 0,
    result_str: [128]u16 = @splat(0),
    comp_form: COMPOSITIONFORM = .{},
    cand_form: CANDIDATEFORM = .{},
};

var g_imcs: [MAX_IMCS]ImcSlot = @splat(.{});
var g_next_imc: usize = 0x03000010;

fn findImcLocked(himc: usize) ?*ImcSlot {
    for (&g_imcs) |*slot| {
        if (slot.used and slot.handle == himc) return slot;
    }
    return null;
}

pub fn immCreateContext() usize {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_imcs) |*slot| {
        if (!slot.used) {
            const h = g_next_imc;
            g_next_imc += 4;
            slot.* = .{ .used = true, .handle = h };
            return h;
        }
    }
    return 0;
}

pub fn immDestroyContext(himc: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    slot.used = false;
    return 1;
}

pub fn immGetContext(hwnd: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_imcs) |*slot| {
        if (slot.used and slot.hwnd == hwnd) return slot.handle;
    }
    for (&g_imcs) |*slot| {
        if (!slot.used) {
            const h = g_next_imc;
            g_next_imc += 4;
            slot.* = .{ .used = true, .handle = h, .hwnd = hwnd };
            return h;
        }
    }
    return 0;
}

pub fn immAssociateContext(hwnd: usize, himc: usize) usize {
    g_lock.lock();
    defer g_lock.unlock();
    var prev: usize = 0;
    for (&g_imcs) |*slot| {
        if (slot.used and slot.hwnd == hwnd) {
            prev = slot.handle;
            slot.hwnd = 0;
        }
    }
    if (findImcLocked(himc)) |slot| {
        slot.hwnd = hwnd;
    }
    return prev;
}

pub fn immGetOpenStatus(himc: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    return if (slot.open) 1 else 0;
}

pub fn immSetOpenStatus(himc: usize, open: i32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    slot.open = (open != 0);
    return 1;
}

pub fn immGetConversionStatus(himc: usize, conv: ?*u32, sent: ?*u32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    if (conv) |c| c.* = slot.conversion;
    if (sent) |s| s.* = slot.sentence;
    return 1;
}

pub fn immSetConversionStatus(himc: usize, conv: u32, sent: u32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    slot.conversion = conv;
    slot.sentence = sent;
    return 1;
}

pub fn immSetCompositionStringW(himc: usize, comp: ?[*]const u16, comp_bytes: u32) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    const chars: usize = @min(@as(usize, comp_bytes / 2), slot.comp_str.len - 1);
    if (comp) |p| {
        @memcpy(slot.comp_str[0..chars], p[0..chars]);
    }
    slot.comp_str[chars] = 0;
    slot.comp_len = chars;
    return 1;
}

pub fn immGetCompositionStringW(himc: usize, index: u32, buf: ?*anyopaque, buf_bytes: u32) i32 {
    const GCS_COMPSTR: u32 = 0x0008;
    const GCS_RESULTSTR: u32 = 0x0800;
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return -1;
    const slice: []const u16 = if (index == GCS_RESULTSTR)
        slot.result_str[0..slot.result_len]
    else if (index == GCS_COMPSTR)
        slot.comp_str[0..slot.comp_len]
    else
        return 0;

    const needed: usize = slice.len * 2;
    if (buf == null or buf_bytes == 0) return @intCast(needed);
    const out_bytes: usize = @min(needed, @as(usize, buf_bytes));
    const out_chars = out_bytes / 2;
    const dst: [*]u16 = @ptrCast(@alignCast(buf.?));
    @memcpy(dst[0..out_chars], slice[0..out_chars]);
    return @intCast(out_chars * 2);
}

pub fn immGetCompositionStringA(himc: usize, index: u32, buf: ?*anyopaque, buf_bytes: u32) i32 {
    var wbuf: [128]u16 = @splat(0);
    const wbytes = immGetCompositionStringW(himc, index, &wbuf, @sizeOf(@TypeOf(wbuf)));
    if (wbytes <= 0) return wbytes;
    const wchars: usize = @intCast(@divTrunc(wbytes, 2));
    if (buf == null or buf_bytes == 0) return @intCast(wchars);
    const dst: [*]u8 = @ptrCast(buf.?);
    const n: usize = @min(wchars, @as(usize, buf_bytes));
    for (0..n) |i| {
        dst[i] = if (wbuf[i] < 0x80) @truncate(wbuf[i]) else '?';
    }
    return @intCast(n);
}

pub fn immSetCompositionWindow(himc: usize, form: ?*const COMPOSITIONFORM) i32 {
    const f = form orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    slot.comp_form = f.*;
    return 1;
}

pub fn immGetCompositionWindow(himc: usize, form: ?*COMPOSITIONFORM) i32 {
    const f = form orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    f.* = slot.comp_form;
    return 1;
}

pub fn immSetCandidateWindow(himc: usize, form: ?*const CANDIDATEFORM) i32 {
    const f = form orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    slot.cand_form = f.*;
    return 1;
}

pub fn immGetCandidateWindow(himc: usize, form: ?*CANDIDATEFORM) i32 {
    const f = form orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    const slot = findImcLocked(himc) orelse return 0;
    f.* = slot.cand_form;
    return 1;
}

// ============================================================================
// 7. UxTheme Core ("Vodka Light" Visual Styles)
// ============================================================================

const MAX_THEMES: usize = 32;

const ThemeSlot = struct {
    used: bool = false,
    handle: usize = 0,
    hwnd: usize = 0,
    dpi: u32 = 96,
    class_len: usize = 0,
    class_name: [48]u8 = @splat(0),
};

var g_themes: [MAX_THEMES]ThemeSlot = @splat(.{});
var g_next_theme: usize = 0x04000010;
var g_theme_active: bool = true;
var g_theme_app_props: u32 = 3; // STAP_ALLOW_NONCLIENT | STAP_ALLOW_CONTROLS

pub fn openThemeData(hwnd: usize, class_list_w: ?[*:0]const u16, dpi: u32) usize {
    const cl = class_list_w orelse return 0;
    var abuf: [48]u8 = @splat(0);
    const wlen = utf16.lenW(cl);
    const alen = utf16.utf16ToAsciiBuf(cl[0..wlen], &abuf);
    if (alen == 0) return 0;

    g_lock.lock();
    defer g_lock.unlock();
    for (&g_themes) |*t| {
        if (!t.used) {
            const h = g_next_theme;
            g_next_theme += 4;
            t.* = .{ .used = true, .handle = h, .hwnd = hwnd, .dpi = if (dpi != 0) dpi else 96 };
            t.class_len = copyNameAscii(abuf[0..alen], &t.class_name);
            return h;
        }
    }
    return 0;
}

pub fn closeThemeData(htheme: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_themes) |*t| {
        if (t.used and t.handle == htheme) {
            t.used = false;
            return S_OK;
        }
    }
    return E_HANDLE;
}

pub fn isThemeActive() i32 {
    return if (g_theme_active) 1 else 0;
}

pub fn getThemeAppProperties() u32 {
    return g_theme_app_props;
}

pub fn setThemeAppProperties(flags: u32) void {
    g_theme_app_props = flags;
}

pub fn getThemeSysColor(color_id: i32) u32 {
    // From-scratch "Vodka Light" palette (COLORREF 0x00BBGGRR)
    return switch (color_id) {
        0 => 0x00D4D4D4, // COLOR_SCROLLBAR
        1 => 0x00805020, // COLOR_BACKGROUND
        2 => 0x00D87800, // COLOR_ACTIVECAPTION (Vodka steel blue)
        3 => 0x00A0A0A0, // COLOR_INACTIVECAPTION
        4 => 0x00F4F4F4, // COLOR_MENU
        5 => 0x00FFFFFF, // COLOR_WINDOW
        6 => 0x00646464, // COLOR_WINDOWFRAME
        7 => 0x001E1E1E, // COLOR_MENUTEXT
        8 => 0x001E1E1E, // COLOR_WINDOWTEXT
        9 => 0x00FFFFFF, // COLOR_CAPTIONTEXT
        13 => 0x00D77800, // COLOR_HIGHLIGHT
        14 => 0x00FFFFFF, // COLOR_HIGHLIGHTTEXT
        15 => 0x00F0F0F0, // COLOR_BTNFACE
        16 => 0x00A0A0A0, // COLOR_BTNSHADOW
        17 => 0x006D6D6D, // COLOR_GRAYTEXT
        18 => 0x001E1E1E, // COLOR_BTNTEXT
        else => 0x00F0F0F0,
    };
}

pub fn getThemeColor(htheme: usize, _: i32, state_id: i32, prop_id: i32, out_color: ?*u32) i32 {
    const out = out_color orelse return E_POINTER;
    g_lock.lock();
    var valid = false;
    for (&g_themes) |*t| {
        if (t.used and t.handle == htheme) {
            valid = true;
            break;
        }
    }
    g_lock.unlock();
    if (!valid) return E_HANDLE;

    const TMT_BORDERCOLOR: i32 = 3801;
    const TMT_FILLCOLOR: i32 = 3802;
    const TMT_TEXTCOLOR: i32 = 3803;
    out.* = switch (prop_id) {
        TMT_BORDERCOLOR => 0x00B4B4B4,
        TMT_FILLCOLOR => if (state_id == 2) 0x00FCE6D0 else if (state_id == 3) 0x00F4CCA0 else 0x00F0F0F0,
        TMT_TEXTCOLOR => 0x001E1E1E,
        else => 0x00F0F0F0,
    };
    return S_OK;
}

pub fn getThemeMetric(htheme: usize, _: i32, _: i32, prop_id: i32, out_val: ?*i32) i32 {
    const out = out_val orelse return E_POINTER;
    g_lock.lock();
    var valid = false;
    for (&g_themes) |*t| {
        if (t.used and t.handle == htheme) {
            valid = true;
            break;
        }
    }
    g_lock.unlock();
    if (!valid) return E_HANDLE;
    out.* = switch (prop_id) {
        2403 => 1, // TMT_BORDERSIZE
        2416 => 16, // TMT_WIDTH
        2417 => 16, // TMT_HEIGHT
        else => 4,
    };
    return S_OK;
}

pub fn drawThemeBackground(htheme: usize, hdc: usize, part_id: i32, state_id: i32, rect: ?*const RECT) i32 {
    const r = rect orelse return E_POINTER;
    var fill_cr: u32 = 0x00F0F0F0;
    const hr = getThemeColor(htheme, part_id, state_id, 3802, &fill_cr);
    if (hr != S_OK) return hr;
    const br = createSolidBrush(fill_cr);
    if (br != 0) {
        _ = fillRectBrush(hdc, r, br);
        _ = deleteObject(br);
    }
    const border_br = createSolidBrush(0x00B4B4B4);
    if (border_br != 0) {
        _ = frameRectBrush(hdc, r, border_br);
        _ = deleteObject(border_br);
    }
    return S_OK;
}

// ============================================================================
// 8. DWM Core (Desktop Window Manager)
// ============================================================================

var g_dwm_enabled: bool = true;
var g_dwm_frame_counter: u32 = 1;

pub fn dwmIsCompositionEnabled(out_enabled: ?*i32) i32 {
    const out = out_enabled orelse return E_POINTER;
    out.* = if (g_dwm_enabled) 1 else 0;
    return S_OK;
}

pub fn dwmExtendFrameIntoClientArea(hwnd: usize, margins: ?*const MARGINS) i32 {
    const m = margins orelse return E_POINTER;
    g_lock.lock();
    defer g_lock.unlock();
    if (findWindowLocked(hwnd)) |w| {
        w.dwm_margins = m.*;
    }
    return S_OK;
}

pub fn dwmGetWindowAttribute(hwnd: usize, attr: u32, pv: ?*anyopaque, cb: u32) i32 {
    const out = pv orelse return E_POINTER;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd);

    const DWMWA_NCRENDERING_ENABLED: u32 = 1;
    const DWMWA_EXTENDED_FRAME_BOUNDS: u32 = 9;
    const DWMWA_CLOAKED: u32 = 14;
    const DWMWA_USE_IMMERSIVE_DARK_MODE: u32 = 20;
    const DWMWA_WINDOW_CORNER_PREFERENCE: u32 = 33;
    const DWMWA_BORDER_COLOR: u32 = 34;
    const DWMWA_CAPTION_COLOR: u32 = 35;
    const DWMWA_TEXT_COLOR: u32 = 36;
    const DWMWA_SYSTEMBACKDROP_TYPE: u32 = 38;

    switch (attr) {
        DWMWA_EXTENDED_FRAME_BOUNDS => {
            if (cb < @sizeOf(RECT)) return E_INVALIDARG;
            const r: *RECT = @ptrCast(@alignCast(out));
            r.* = if (w) |win| win.rect else RECT{ .left = 0, .top = 0, .right = 1920, .bottom = 1080 };
            return S_OK;
        },
        DWMWA_NCRENDERING_ENABLED, DWMWA_CLOAKED, DWMWA_USE_IMMERSIVE_DARK_MODE, DWMWA_WINDOW_CORNER_PREFERENCE, DWMWA_BORDER_COLOR, DWMWA_CAPTION_COLOR, DWMWA_TEXT_COLOR, DWMWA_SYSTEMBACKDROP_TYPE => {
            if (cb < 4) return E_INVALIDARG;
            const val: *u32 = @ptrCast(@alignCast(out));
            val.* = switch (attr) {
                DWMWA_NCRENDERING_ENABLED => if (w) |win| win.dwm_nc_rendering else 1,
                DWMWA_CLOAKED => 0,
                DWMWA_USE_IMMERSIVE_DARK_MODE => if (w) |win| win.dwm_dark_mode else 0,
                DWMWA_WINDOW_CORNER_PREFERENCE => if (w) |win| win.dwm_corner_pref else 0,
                DWMWA_BORDER_COLOR => if (w) |win| win.dwm_border_color else 0xFFFFFFFF,
                DWMWA_CAPTION_COLOR => if (w) |win| win.dwm_caption_color else 0xFFFFFFFF,
                DWMWA_TEXT_COLOR => if (w) |win| win.dwm_text_color else 0xFFFFFFFF,
                DWMWA_SYSTEMBACKDROP_TYPE => if (w) |win| win.dwm_backdrop else 0,
                else => 0,
            };
            return S_OK;
        },
        else => return E_INVALIDARG,
    }
}

pub fn dwmSetWindowAttribute(hwnd: usize, attr: u32, pv: ?*const anyopaque, cb: u32) i32 {
    const src = pv orelse return E_POINTER;
    if (cb < 4) return E_INVALIDARG;
    const val: u32 = @as(*const u32, @ptrCast(@alignCast(src))).*;
    g_lock.lock();
    defer g_lock.unlock();
    const w = findWindowLocked(hwnd) orelse return S_OK;

    switch (attr) {
        2 => w.dwm_nc_rendering = val, // DWMWA_NCRENDERING_POLICY
        19, 20 => w.dwm_dark_mode = val, // DWMWA_USE_IMMERSIVE_DARK_MODE (pre-20H1 & 20H1+)
        33 => w.dwm_corner_pref = val,
        34 => w.dwm_border_color = val,
        35 => w.dwm_caption_color = val,
        36 => w.dwm_text_color = val,
        38 => w.dwm_backdrop = val,
        else => {},
    }
    return S_OK;
}

pub fn dwmGetCompositionTimingInfo(info: ?*DWM_TIMING_INFO) i32 {
    const out = info orelse return E_POINTER;
    if (out.cbSize < @sizeOf(DWM_TIMING_INFO)) return E_INVALIDARG;
    g_lock.lock();
    g_dwm_frame_counter +%= 1;
    const fc = g_dwm_frame_counter;
    g_lock.unlock();
    out.* = .{
        .cbSize = @sizeOf(DWM_TIMING_INFO),
        .rateRefresh = .{ .uiNumerator = 60000, .uiDenominator = 1000 },
        .qpcRefreshPeriod = 166667,
        .rateCompose = .{ .uiNumerator = 60000, .uiDenominator = 1000 },
        .cRefresh = fc,
        .cFrame = fc,
        .cFrameDisplayed = fc,
        .cFramesDisplayed = fc,
        .cFramesComplete = fc,
    };
    return S_OK;
}

// ============================================================================
// 9. Print Spooler Core + PostScript Level 2/3 Page Generator
// ============================================================================

const MAX_PRINTERS: usize = 8;
const MAX_OPEN_PRINTERS: usize = 16;
const MAX_PRINT_JOBS: usize = 16;
const MAX_JOB_BUF: usize = 4096;

pub const PrinterEntry = struct {
    used: bool = false,
    name_len: usize = 0,
    name: [64]u8 = @splat(0),
    desc_len: usize = 0,
    desc: [96]u8 = @splat(0),
    port_len: usize = 0,
    port: [32]u8 = @splat(0),
    driver_len: usize = 0,
    driver: [48]u8 = @splat(0),
};

const OpenPrinterSlot = struct {
    used: bool = false,
    handle: usize = 0,
    printer_idx: usize = 0,
    active_job_id: u32 = 0,
    in_page: bool = false,
};

const PrintJobSlot = struct {
    used: bool = false,
    job_id: u32 = 0,
    printer_idx: usize = 0,
    doc_name_len: usize = 0,
    doc_name: [64]u8 = @splat(0),
    pages: u32 = 0,
    total_bytes: u32 = 0,
    completed: bool = false,
    data_len: usize = 0,
    data: [MAX_JOB_BUF]u8 = @splat(0),
};

var g_spool_init: bool = false;
var g_printers: [MAX_PRINTERS]PrinterEntry = @splat(.{});
var g_default_printer_idx: usize = 0;
var g_open_printers: [MAX_OPEN_PRINTERS]OpenPrinterSlot = @splat(.{});
var g_next_printer_handle: usize = 0x05000010;
var g_jobs: [MAX_PRINT_JOBS]PrintJobSlot = @splat(.{});
var g_next_job_id: u32 = 1;

fn ensureSpoolInitLocked() void {
    if (g_spool_init) return;
    g_spool_init = true;
    _ = addPrinterEntryLocked("Vodka PDF Printer", "Vodka From-Scratch PDF Virtual Printer", "FILE:", "vodkaps.drv");
    _ = addPrinterEntryLocked("Vodka PostScript Printer", "Vodka PostScript Level 3 Virtual Printer", "LPT1:", "vodkaps.drv");
    g_default_printer_idx = 0;
}

fn addPrinterEntryLocked(name: []const u8, desc: []const u8, port: []const u8, driver: []const u8) ?usize {
    for (&g_printers, 0..) |*p, idx| {
        if (!p.used) {
            p.* = .{ .used = true };
            p.name_len = copyNameAscii(name, &p.name);
            p.desc_len = copyNameAscii(desc, &p.desc);
            p.port_len = copyNameAscii(port, &p.port);
            p.driver_len = copyNameAscii(driver, &p.driver);
            return idx;
        }
    }
    return null;
}

pub fn openPrinterAscii(name_opt: ?[]const u8, out_handle: ?*usize) i32 {
    const out = out_handle orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    ensureSpoolInitLocked();

    var p_idx: usize = g_default_printer_idx;
    if (name_opt) |name| {
        if (name.len > 0) {
            var found: ?usize = null;
            for (&g_printers, 0..) |*p, idx| {
                if (p.used and utf16.eqlAsciiIgnoreCase(p.name[0..p.name_len], name)) {
                    found = idx;
                    break;
                }
            }
            p_idx = found orelse return 0;
        }
    }

    for (&g_open_printers) |*op| {
        if (!op.used) {
            const h = g_next_printer_handle;
            g_next_printer_handle += 4;
            op.* = .{ .used = true, .handle = h, .printer_idx = p_idx };
            out.* = h;
            return 1;
        }
    }
    return 0;
}

pub fn closePrinter(hprinter: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_open_printers) |*op| {
        if (op.used and op.handle == hprinter) {
            op.used = false;
            return 1;
        }
    }
    return 0;
}

pub fn startDocPrinterAscii(hprinter: usize, doc_name: []const u8) u32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_open_printers) |*op| {
        if (op.used and op.handle == hprinter) {
            for (&g_jobs) |*j| {
                if (!j.used) {
                    const jid = g_next_job_id;
                    g_next_job_id +%= 1;
                    j.* = .{ .used = true, .job_id = jid, .printer_idx = op.printer_idx };
                    j.doc_name_len = copyNameAscii(if (doc_name.len > 0) doc_name else "Vodka Document", &j.doc_name);
                    op.active_job_id = jid;
                    return jid;
                }
            }
            return 0;
        }
    }
    return 0;
}

pub fn startPagePrinter(hprinter: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_open_printers) |*op| {
        if (op.used and op.handle == hprinter and op.active_job_id != 0) {
            op.in_page = true;
            for (&g_jobs) |*j| {
                if (j.used and j.job_id == op.active_job_id) {
                    j.pages += 1;
                    return 1;
                }
            }
        }
    }
    return 0;
}

pub fn endPagePrinter(hprinter: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_open_printers) |*op| {
        if (op.used and op.handle == hprinter) {
            op.in_page = false;
            return 1;
        }
    }
    return 0;
}

pub fn writePrinter(hprinter: usize, buf: ?[*]const u8, cb: u32, written: ?*u32) i32 {
    const src = buf orelse return 0;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_open_printers) |*op| {
        if (op.used and op.handle == hprinter) {
            for (&g_jobs) |*j| {
                if (j.used and j.job_id == op.active_job_id) {
                    const avail = MAX_JOB_BUF - j.data_len;
                    const n: usize = @min(@as(usize, cb), avail);
                    @memcpy(j.data[j.data_len .. j.data_len + n], src[0..n]);
                    j.data_len += n;
                    j.total_bytes += cb;
                    if (written) |w| w.* = cb;
                    return 1;
                }
            }
            // Allow raw write even before StartDoc
            if (written) |w| w.* = cb;
            return 1;
        }
    }
    return 0;
}

pub fn endDocPrinter(hprinter: usize) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_open_printers) |*op| {
        if (op.used and op.handle == hprinter and op.active_job_id != 0) {
            for (&g_jobs) |*j| {
                if (j.used and j.job_id == op.active_job_id) {
                    j.completed = true;
                }
            }
            op.active_job_id = 0;
            op.in_page = false;
            return 1;
        }
    }
    return 0;
}

pub fn getPrinterCount() u32 {
    g_lock.lock();
    defer g_lock.unlock();
    ensureSpoolInitLocked();
    var c: u32 = 0;
    for (&g_printers) |*p| {
        if (p.used) c += 1;
    }
    return c;
}

pub fn getDefaultPrinterAscii(buf: []u8) usize {
    g_lock.lock();
    defer g_lock.unlock();
    ensureSpoolInitLocked();
    const p = &g_printers[g_default_printer_idx];
    if (!p.used or buf.len == 0) return 0;
    const n: usize = @min(p.name_len, buf.len - 1);
    @memcpy(buf[0..n], p.name[0..n]);
    buf[n] = 0;
    return n;
}

pub fn setDefaultPrinterAscii(name: []const u8) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    ensureSpoolInitLocked();
    for (&g_printers, 0..) |*p, idx| {
        if (p.used and utf16.eqlAsciiIgnoreCase(p.name[0..p.name_len], name)) {
            g_default_printer_idx = idx;
            return 1;
        }
    }
    return 0;
}

pub fn getPrinterInfoByIndex(idx: usize) ?PrinterEntry {
    g_lock.lock();
    defer g_lock.unlock();
    ensureSpoolInitLocked();
    var seen: usize = 0;
    for (&g_printers) |*p| {
        if (p.used) {
            if (seen == idx) return p.*;
            seen += 1;
        }
    }
    return null;
}

pub fn getJobBytesReadback(job_id: u32, dst: []u8) usize {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_jobs) |*j| {
        if (j.used and j.job_id == job_id) {
            const n: usize = @min(j.data_len, dst.len);
            @memcpy(dst[0..n], j.data[0..n]);
            return n;
        }
    }
    return 0;
}

/// Generate a valid PostScript Level 3 document with title & body text into `out`.
pub fn generatePostScriptPage(title: []const u8, body: []const u8, out: []u8) usize {
    var pos: usize = 0;
    const append = struct {
        fn put(buf: []u8, p: *usize, s: []const u8) void {
            const avail = buf.len - p.*;
            const n: usize = @min(s.len, avail);
            @memcpy(buf[p.* .. p.* + n], s[0..n]);
            p.* += n;
        }
    }.put;

    append(out, &pos, "%!PS-Adobe-3.0\n");
    append(out, &pos, "%%Creator: Vodka PostScript Driver\n");
    append(out, &pos, "%%Title: ");
    append(out, &pos, title);
    append(out, &pos, "\n%%Pages: 1\n%%EndComments\n");
    append(out, &pos, "%%Page: 1 1\n");
    append(out, &pos, "/Helvetica findfont 12 scalefont setfont\n");
    append(out, &pos, "72 720 moveto (");
    append(out, &pos, body);
    append(out, &pos, ") show\nshowpage\n%%Trailer\n%%EOF\n");
    return pos;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "win_core Window Manager lifecycle, properties, timers, clipboard, and messages" {
    const atom = registerClassAscii("VodkaCoreTestWnd", 3, @intFromPtr(&defaultWndProc), 0, 0, 0, 0, 0, 0, 0);
    try std.testing.expect(atom >= 0xC001);

    const title_w = [_]u16{ 'H', 'e', 'l', 'l', 'o' };
    const hwnd = createWindow(0, .{ .name = "VodkaCoreTestWnd" }, &title_w, WS_VISIBLE | WS_CAPTION, 10, 20, 400, 300, 0, 0, 0);
    try std.testing.expect(hwnd != 0);
    try std.testing.expectEqual(@as(i32, 1), isWindow(hwnd));
    try std.testing.expectEqual(@as(i32, 1), isWindowVisible(hwnd));

    // Properties
    try std.testing.expectEqual(@as(i32, 1), setPropAscii(hwnd, "GarrisonTag", 0xCAFE));
    try std.testing.expectEqual(@as(usize, 0xCAFE), getPropAscii(hwnd, "garrisontag"));
    try std.testing.expectEqual(@as(usize, 0xCAFE), removePropAscii(hwnd, "GarrisonTag"));
    try std.testing.expectEqual(@as(usize, 0), getPropAscii(hwnd, "GarrisonTag"));

    // Timers + Message Queue
    try std.testing.expectEqual(@as(usize, 7), setTimer(hwnd, 7, 16, 0));
    try std.testing.expectEqual(@as(i32, 1), postMessage(hwnd, WM_USER + 1, 42, -9));
    var msg: MSG = .{};
    try std.testing.expectEqual(@as(i32, 1), peekMessage(&msg, hwnd, 0, 0, PM_REMOVE));
    try std.testing.expectEqual(WM_USER + 1, msg.message);
    try std.testing.expectEqual(@as(usize, 42), msg.wParam);
    try std.testing.expectEqual(@as(i32, 1), killTimer(hwnd, 7));

    // Clipboard
    try std.testing.expectEqual(@as(i32, 1), openClipboard(hwnd));
    try std.testing.expectEqual(@as(i32, 1), emptyClipboard());
    const cf = registerClipboardFormatAscii("VodkaCustomClip");
    try std.testing.expect(cf >= 0xC000);
    try std.testing.expectEqual(@as(usize, 0x12345), setClipboardData(cf, 0x12345));
    try std.testing.expectEqual(@as(i32, 1), isClipboardFormatAvailable(cf));
    try std.testing.expectEqual(@as(usize, 0x12345), getClipboardData(cf));
    try std.testing.expectEqual(@as(i32, 1), closeClipboard());

    try std.testing.expectEqual(@as(i32, 1), destroyWindow(hwnd));
    try std.testing.expectEqual(@as(i32, 0), isWindow(hwnd));
}

test "win_core GDI32 DIB rasterization, AlphaBlend, TransparentBlt, GradientFill, and Region algebra" {
    const dc1 = createCompatibleDC(0);
    const dc2 = createCompatibleDC(0);
    defer _ = deleteDC(dc1);
    defer _ = deleteDC(dc2);

    var bmi = BITMAPINFO{};
    bmi.bmiHeader.biWidth = 32;
    bmi.bmiHeader.biHeight = -32;
    var bits1: ?*anyopaque = null;
    var bits2: ?*anyopaque = null;
    const bmp1 = createDIBSection(&bmi, &bits1);
    const bmp2 = createDIBSection(&bmi, &bits2);
    defer _ = deleteObject(bmp1);
    defer _ = deleteObject(bmp2);
    try std.testing.expect(bmp1 != 0 and bits1 != null);
    try std.testing.expect(bmp2 != 0 and bits2 != null);

    _ = selectObject(dc1, bmp1);
    _ = selectObject(dc2, bmp2);

    // Fill dc1 with blue (0x00FF0000 in COLORREF), dc2 with red (0x000000FF)
    const br_blue = createSolidBrush(0x00FF0000);
    const br_red = createSolidBrush(0x000000FF);
    defer _ = deleteObject(br_blue);
    defer _ = deleteObject(br_red);
    const full = RECT{ .left = 0, .top = 0, .right = 32, .bottom = 32 };
    _ = fillRectBrush(dc1, &full, br_blue);
    _ = fillRectBrush(dc2, &full, br_red);
    try std.testing.expectEqual(@as(u32, 0x00FF0000), getPixel(dc1, 5, 5));

    // AlphaBlend 50% red over blue -> purple
    const bf = BLENDFUNCTION{ .BlendOp = AC_SRC_OVER, .SourceConstantAlpha = 128, .AlphaFormat = 0 };
    try std.testing.expectEqual(@as(i32, 1), alphaBlend(dc1, 0, 0, 16, 16, dc2, 0, 0, 16, 16, bf));
    const blended = getPixel(dc1, 4, 4);
    try std.testing.expect((blended & 0xFF) > 100); // red channel
    try std.testing.expect(((blended >> 16) & 0xFF) > 100); // blue channel

    // Region algebra: OR, AND, DIFF, XOR
    const r1 = createRectRgn(0, 0, 10, 10);
    const r2 = createRectRgn(5, 5, 15, 15);
    const rd = createRectRgn(0, 0, 0, 0);
    defer _ = deleteObject(r1);
    defer _ = deleteObject(r2);
    defer _ = deleteObject(rd);

    try std.testing.expectEqual(SIMPLEREGION, combineRgn(rd, r1, r2, RGN_AND));
    try std.testing.expectEqual(@as(i32, 1), ptInRegion(rd, 7, 7));
    try std.testing.expectEqual(@as(i32, 0), ptInRegion(rd, 2, 2));

    try std.testing.expect(combineRgn(rd, r1, r2, RGN_DIFF) >= SIMPLEREGION);
    try std.testing.expectEqual(@as(i32, 1), ptInRegion(rd, 2, 2));
    try std.testing.expectEqual(@as(i32, 0), ptInRegion(rd, 7, 7));

    try std.testing.expect(combineRgn(rd, r1, r2, RGN_XOR) >= SIMPLEREGION);
    try std.testing.expectEqual(@as(i32, 1), ptInRegion(rd, 2, 2));
    try std.testing.expectEqual(@as(i32, 1), ptInRegion(rd, 12, 12));
    try std.testing.expectEqual(@as(i32, 0), ptInRegion(rd, 7, 7));
}

test "win_core IMM32, UxTheme, DWM, and Print Spooler + PostScript generator" {
    // IMM32
    const imc = immCreateContext();
    defer _ = immDestroyContext(imc);
    try std.testing.expectEqual(@as(i32, 1), immSetOpenStatus(imc, 1));
    try std.testing.expectEqual(@as(i32, 1), immGetOpenStatus(imc));
    const comp = [_]u16{ 'V', 'o', 'd', 'k', 'a' };
    try std.testing.expectEqual(@as(i32, 1), immSetCompositionStringW(imc, &comp, 10));
    var out_w: [16]u16 = @splat(0);
    try std.testing.expectEqual(@as(i32, 10), immGetCompositionStringW(imc, 0x0008, &out_w, 32));
    try std.testing.expectEqual(@as(u16, 'V'), out_w[0]);

    // UxTheme
    const cls_w = [_:0]u16{ 'B', 'U', 'T', 'T', 'O', 'N' };
    const th = openThemeData(0, &cls_w, 96);
    try std.testing.expect(th != 0);
    var col: u32 = 0;
    try std.testing.expectEqual(S_OK, getThemeColor(th, 1, 1, 3802, &col));
    try std.testing.expectEqual(@as(u32, 0x00F0F0F0), col);
    try std.testing.expectEqual(S_OK, closeThemeData(th));

    // DWM
    var enabled: i32 = 0;
    try std.testing.expectEqual(S_OK, dwmIsCompositionEnabled(&enabled));
    try std.testing.expectEqual(@as(i32, 1), enabled);
    var timing = DWM_TIMING_INFO{};
    try std.testing.expectEqual(S_OK, dwmGetCompositionTimingInfo(&timing));
    try std.testing.expectEqual(@as(u32, 60000), timing.rateRefresh.uiNumerator);

    // Print Spooler + PostScript
    var hp: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), openPrinterAscii("Vodka PDF Printer", &hp));
    const jid = startDocPrinterAscii(hp, "Invoice");
    try std.testing.expect(jid != 0);
    try std.testing.expectEqual(@as(i32, 1), startPagePrinter(hp));
    var ps_buf: [512]u8 = undefined;
    const ps_len = generatePostScriptPage("Invoice", "Vodka From-Scratch Print", &ps_buf);
    var written: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), writePrinter(hp, &ps_buf, @intCast(ps_len), &written));
    try std.testing.expectEqual(@as(u32, @intCast(ps_len)), written);
    try std.testing.expectEqual(@as(i32, 1), endPagePrinter(hp));
    try std.testing.expectEqual(@as(i32, 1), endDocPrinter(hp));
    try std.testing.expectEqual(@as(i32, 1), closePrinter(hp));

    var readback: [512]u8 = undefined;
    const rlen = getJobBytesReadback(jid, &readback);
    try std.testing.expect(std.mem.startsWith(u8, readback[0..rlen], "%!PS-Adobe-3.0"));
}
