// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msvcp140_2.dll — MSVC C++17 Special Mathematical Functions runtime.
// Exports all 42 ISO C++17 __std_smf_* f64/f32 special math routines plus __std_smf_hypot3/f.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("stl_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetStlVersion() callconv(.c) u32 {
    return 1402;
}

// 1-2. Associated Laguerre
pub export fn __std_smf_assoc_laguerre(n: u32, m: u32, x: f64) callconv(.c) f64 {
    return core.smfAssocLaguerre(n, m, x);
}
pub export fn __std_smf_assoc_laguerref(n: u32, m: u32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfAssocLaguerre(n, m, @floatCast(x)));
}

// 3-4. Associated Legendre
pub export fn __std_smf_assoc_legendre(l: u32, m: u32, x: f64) callconv(.c) f64 {
    return core.smfAssocLegendre(l, m, x);
}
pub export fn __std_smf_assoc_legendref(l: u32, m: u32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfAssocLegendre(l, m, @floatCast(x)));
}

// 5-6. Beta
pub export fn __std_smf_beta(x: f64, y: f64) callconv(.c) f64 {
    return core.smfBeta(x, y);
}
pub export fn __std_smf_betaf(x: f32, y: f32) callconv(.c) f32 {
    return @floatCast(core.smfBeta(@floatCast(x), @floatCast(y)));
}

// 7-8. Complete Elliptic Integral of the First Kind
pub export fn __std_smf_comp_ellint_1(k: f64) callconv(.c) f64 {
    return core.smfCompEllint1(k);
}
pub export fn __std_smf_comp_ellint_1f(k: f32) callconv(.c) f32 {
    return @floatCast(core.smfCompEllint1(@floatCast(k)));
}

// 9-10. Complete Elliptic Integral of the Second Kind
pub export fn __std_smf_comp_ellint_2(k: f64) callconv(.c) f64 {
    return core.smfCompEllint2(k);
}
pub export fn __std_smf_comp_ellint_2f(k: f32) callconv(.c) f32 {
    return @floatCast(core.smfCompEllint2(@floatCast(k)));
}

// 11-12. Complete Elliptic Integral of the Third Kind
pub export fn __std_smf_comp_ellint_3(k: f64, nu: f64) callconv(.c) f64 {
    return core.smfCompEllint3(k, nu);
}
pub export fn __std_smf_comp_ellint_3f(k: f32, nu: f32) callconv(.c) f32 {
    return @floatCast(core.smfCompEllint3(@floatCast(k), @floatCast(nu)));
}

// 13-14. Regular Modified Cylindrical Bessel
pub export fn __std_smf_cyl_bessel_i(nu: f64, x: f64) callconv(.c) f64 {
    return core.smfCylBesselI(nu, x);
}
pub export fn __std_smf_cyl_bessel_if(nu: f32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfCylBesselI(@floatCast(nu), @floatCast(x)));
}

// 15-16. Cylindrical Bessel of the First Kind
pub export fn __std_smf_cyl_bessel_j(nu: f64, x: f64) callconv(.c) f64 {
    return core.smfCylBesselJ(nu, x);
}
pub export fn __std_smf_cyl_bessel_jf(nu: f32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfCylBesselJ(@floatCast(nu), @floatCast(x)));
}

// 17-18. Irregular Modified Cylindrical Bessel
pub export fn __std_smf_cyl_bessel_k(nu: f64, x: f64) callconv(.c) f64 {
    return core.smfCylBesselK(nu, x);
}
pub export fn __std_smf_cyl_bessel_kf(nu: f32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfCylBesselK(@floatCast(nu), @floatCast(x)));
}

// 19-20. Cylindrical Neumann
pub export fn __std_smf_cyl_neumann(nu: f64, x: f64) callconv(.c) f64 {
    return core.smfCylNeumann(nu, x);
}
pub export fn __std_smf_cyl_neumannf(nu: f32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfCylNeumann(@floatCast(nu), @floatCast(x)));
}

// 21-22. Incomplete Elliptic Integral of the First Kind
pub export fn __std_smf_ellint_1(k: f64, phi: f64) callconv(.c) f64 {
    return core.smfEllint1(k, phi);
}
pub export fn __std_smf_ellint_1f(k: f32, phi: f32) callconv(.c) f32 {
    return @floatCast(core.smfEllint1(@floatCast(k), @floatCast(phi)));
}

// 23-24. Incomplete Elliptic Integral of the Second Kind
pub export fn __std_smf_ellint_2(k: f64, phi: f64) callconv(.c) f64 {
    return core.smfEllint2(k, phi);
}
pub export fn __std_smf_ellint_2f(k: f32, phi: f32) callconv(.c) f32 {
    return @floatCast(core.smfEllint2(@floatCast(k), @floatCast(phi)));
}

// 25-26. Incomplete Elliptic Integral of the Third Kind
pub export fn __std_smf_ellint_3(k: f64, nu: f64, phi: f64) callconv(.c) f64 {
    return core.smfEllint3(k, nu, phi);
}
pub export fn __std_smf_ellint_3f(k: f32, nu: f32, phi: f32) callconv(.c) f32 {
    return @floatCast(core.smfEllint3(@floatCast(k), @floatCast(nu), @floatCast(phi)));
}

// 27-28. Exponential Integral
pub export fn __std_smf_expint(x: f64) callconv(.c) f64 {
    return core.smfExpint(x);
}
pub export fn __std_smf_expintf(x: f32) callconv(.c) f32 {
    return @floatCast(core.smfExpint(@floatCast(x)));
}

// 29-30. Hermite Polynomial
pub export fn __std_smf_hermite(n: u32, x: f64) callconv(.c) f64 {
    return core.smfHermite(n, x);
}
pub export fn __std_smf_hermitef(n: u32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfHermite(n, @floatCast(x)));
}

// 31-32. Laguerre Polynomial
pub export fn __std_smf_laguerre(n: u32, x: f64) callconv(.c) f64 {
    return core.smfLaguerre(n, x);
}
pub export fn __std_smf_laguerref(n: u32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfLaguerre(n, @floatCast(x)));
}

// 33-34. Legendre Polynomial
pub export fn __std_smf_legendre(n: u32, x: f64) callconv(.c) f64 {
    return core.smfLegendre(n, x);
}
pub export fn __std_smf_legendref(n: u32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfLegendre(n, @floatCast(x)));
}

// 35-36. Riemann Zeta Function
pub export fn __std_smf_riemann_zeta(x: f64) callconv(.c) f64 {
    return core.smfRiemannZeta(x);
}
pub export fn __std_smf_riemann_zetaf(x: f32) callconv(.c) f32 {
    return @floatCast(core.smfRiemannZeta(@floatCast(x)));
}

// 37-38. Spherical Bessel of the First Kind
pub export fn __std_smf_sph_bessel(n: u32, x: f64) callconv(.c) f64 {
    return core.smfSphBessel(n, x);
}
pub export fn __std_smf_sph_besself(n: u32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfSphBessel(n, @floatCast(x)));
}

// 39-40. Spherical Associated Legendre
pub export fn __std_smf_sph_legendre(l: u32, m: u32, theta: f64) callconv(.c) f64 {
    return core.smfSphLegendre(l, m, theta);
}
pub export fn __std_smf_sph_legendref(l: u32, m: u32, theta: f32) callconv(.c) f32 {
    return @floatCast(core.smfSphLegendre(l, m, @floatCast(theta)));
}

// 41-42. Spherical Neumann
pub export fn __std_smf_sph_neumann(n: u32, x: f64) callconv(.c) f64 {
    return core.smfSphNeumann(n, x);
}
pub export fn __std_smf_sph_neumannf(n: u32, x: f32) callconv(.c) f32 {
    return @floatCast(core.smfSphNeumann(n, @floatCast(x)));
}

// Bonus 3D hypot helper exported by msvcp140_2.dll
pub export fn __std_smf_hypot3(x: f64, y: f64, z: f64) callconv(.c) f64 {
    return core.smfHypot3(x, y, z);
}
pub export fn __std_smf_hypot3f(x: f32, y: f32, z: f32) callconv(.c) f32 {
    return @floatCast(core.smfHypot3(@floatCast(x), @floatCast(y), @floatCast(z)));
}

test "msvcp140_2 all C++17 special math exports" {
    try std.testing.expectEqual(@as(u32, 1402), VodkaGetStlVersion());
    try std.testing.expectApproxEqAbs(@as(f64, 40.0), __std_smf_hermite(3, 2.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f32, 40.0), __std_smf_hermitef(3, 2.0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f64, -0.125), __std_smf_legendre(2, 0.5), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f32, -0.125), __std_smf_legendref(2, 0.5), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0 / 12.0), __std_smf_beta(2.0, 3.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0 / 12.0), __std_smf_betaf(2.0, 3.0), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 1.6449340668482264), __std_smf_riemann_zeta(2.0), 1e-11);
    try std.testing.expectEqual(@as(f64, 1.0), __std_smf_cyl_bessel_j(0.0, 0.0));
    try std.testing.expectApproxEqAbs(@as(f64, 13.0), __std_smf_hypot3(3.0, 4.0, 12.0), 1e-12);
}
