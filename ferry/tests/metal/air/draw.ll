; SPDX-License-Identifier: GPL-3.0-or-later
; A vertex function and three fragment functions in the form a precompiled
; Metal library carries its shaders: LLVM IR with Metal's built-in
; functions as air.* calls, and descriptions of each entry point's
; arguments and results in !air.vertex and !air.fragment. Written by hand
; for Ferry's tests (tests/tools/make_metallib.py builds the .metallib);
; the equivalent Metal source:
;
;   struct V { float2 pos [[attribute(0)]]; float4 col [[attribute(1)]]; };
;   struct O { float4 position [[position]]; float2 uv; float4 col; };
;   vertex O vs_air(V in [[stage_in]], constant float4 &xf [[buffer(1)]]) {
;     O o; o.position = float4(in.pos * xf.xy + xf.zw, 0, 1);
;     o.uv = in.pos * 1.5 + 0.5; o.col = in.col; return o;
;   }
;   fragment float4 fs_air_tex(O in [[stage_in]], texture2d<float> t [[texture(0)]],
;                              sampler s [[sampler(0)]]) {
;     return t.sample(s, in.uv) * in.col;
;   }
;   fragment float4 fs_air_lod(O in [[stage_in]], texture2d<float> t [[texture(1)]]) {
;     constexpr sampler s(filter::linear);
;     return t.sample(s, in.uv * 0.8, level(1.25)) + float4(0, 0, float(t.get_width()) / 128.0, 0);
;   }
;   fragment float4 fs_air_ring(O in [[stage_in]]) {
;     float d = length(in.uv - 0.5) - 0.3;
;     float w = fwidth(d);
;     float a = 1.0 - smoothstep(-w, w, abs(d) - 0.05);
;     if (a < 0.02) discard_fragment();
;     return float4(a, dfdx(in.uv.x) * 8.0, in.col.b, 1);
;   }
target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
target triple = "air64-apple-macosx14.0.0"

%O = type { <4 x float>, <2 x float>, <4 x float> }

; filter::linear, as a Mac's compiler writes it (freemac 1.368)
@__air_sampler_state = internal addrspace(2) constant i64 -9188470239253755319, align 8

define %O @vs_air(<2 x float> noundef %pos, <4 x float> noundef %col, ptr addrspace(2) noundef %xf) {
  %x = load <4 x float>, ptr addrspace(2) %xf, align 16
  %scale = shufflevector <4 x float> %x, <4 x float> poison, <2 x i32> <i32 0, i32 1>
  %move = shufflevector <4 x float> %x, <4 x float> poison, <2 x i32> <i32 2, i32 3>
  %p0 = fmul <2 x float> %pos, %scale
  %p1 = fadd <2 x float> %p0, %move
  %p4 = shufflevector <2 x float> %p1, <2 x float> <float 0.0, float 1.0>, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %u0 = fmul <2 x float> %pos, <float 1.5, float 1.5>
  %uv = fadd <2 x float> %u0, <float 0.5, float 0.5>
  %o0 = insertvalue %O undef, <4 x float> %p4, 0
  %o1 = insertvalue %O %o0, <2 x float> %uv, 1
  %o2 = insertvalue %O %o1, <4 x float> %col, 2
  ret %O %o2
}

define <4 x float> @fs_air_tex(<4 x float> noundef %position, <2 x float> noundef %uv, <4 x float> noundef %col,
                               ptr addrspace(1) noundef %t, ptr addrspace(2) noundef %s) {
  %r = call { <4 x float>, i8 } @air.sample_texture_2d.v4f32(ptr addrspace(1) %t, ptr addrspace(2) %s,
                                   <2 x float> %uv, i1 false, <2 x i32> zeroinitializer, i1 false, float 0.0,
                                   float 0.0, i32 0)
  %c = extractvalue { <4 x float>, i8 } %r, 0
  %m = fmul <4 x float> %c, %col
  ret <4 x float> %m
}

define <4 x float> @fs_air_lod(<4 x float> noundef %position, <2 x float> noundef %uv, ptr addrspace(1) noundef %t) {
  %at = fmul <2 x float> %uv, <float 0x3FE99999A0000000, float 0x3FE99999A0000000>
  %r = call { <4 x float>, i8 } @air.sample_texture_2d.v4f32(ptr addrspace(1) %t,
                                   ptr addrspace(2) @__air_sampler_state, <2 x float> %at, i1 false,
                                   <2 x i32> zeroinitializer, i1 true, float 1.25, float 0.0, i32 0)
  %c = extractvalue { <4 x float>, i8 } %r, 0
  %w = call i32 @air.get_width_texture_2d(ptr addrspace(1) %t, i32 0)
  %wf = uitofp i32 %w to float
  %b = fdiv float %wf, 128.0
  %add = insertelement <4 x float> zeroinitializer, float %b, i32 2
  %o = fadd <4 x float> %c, %add
  ret <4 x float> %o
}

define <4 x float> @fs_air_ring(<4 x float> noundef %position, <2 x float> noundef %uv, <4 x float> noundef %col) {
  %c = fsub <2 x float> %uv, <float 0.5, float 0.5>
  %l = call float @air.fast_length.v2f32(<2 x float> %c)
  %d = fsub float %l, 0x3FD3333340000000
  %w = call float @air.fwidth.f32(float %d)
  %nw = fneg float %w
  %ad = call float @air.fast_fabs.f32(float %d)
  %e = fsub float %ad, 0x3FA99999A0000000
  %s = call float @air.fast_smoothstep.f32(float %nw, float %w, float %e)
  %a = fsub float 1.0, %s
  %low = fcmp olt float %a, 0x3F947AE140000000
  br i1 %low, label %gone, label %keep

gone:
  call void @air.discard_fragment()
  br label %keep

keep:
  %ux = extractelement <2 x float> %uv, i32 0
  %dx = call float @air.dfdx.f32(float %ux)
  %g = fmul float %dx, 8.0
  %bl = extractelement <4 x float> %col, i32 2
  %r0 = insertelement <4 x float> <float 0.0, float 0.0, float 0.0, float 1.0>, float %a, i32 0
  %r1 = insertelement <4 x float> %r0, float %g, i32 1
  %r2 = insertelement <4 x float> %r1, float %bl, i32 2
  ret <4 x float> %r2
}

declare { <4 x float>, i8 } @air.sample_texture_2d.v4f32(ptr addrspace(1), ptr addrspace(2), <2 x float>, i1,
                                                        <2 x i32>, i1, float, float, i32)
declare i32 @air.get_width_texture_2d(ptr addrspace(1), i32)
declare float @air.fast_length.v2f32(<2 x float>)
declare float @air.fwidth.f32(float)
declare float @air.dfdx.f32(float)
declare float @air.fast_fabs.f32(float)
declare float @air.fast_smoothstep.f32(float, float, float)
declare void @air.discard_fragment()

!air.vertex = !{!0}
!air.fragment = !{!10, !20, !30}
!air.version = !{!99}

!0 = !{ptr @vs_air, !1, !5}
!1 = !{!2, !3, !4}
!2 = !{!"air.position", !"air.arg_type_name", !"float4", !"air.arg_name", !"position"}
!3 = !{!"air.vertex_output", !"generated(2uvDv2_f)", !"air.arg_type_name", !"float2", !"air.arg_name", !"uv"}
!4 = !{!"air.vertex_output", !"generated(3colDv4_f)", !"air.arg_type_name", !"float4", !"air.arg_name", !"col"}
!5 = !{!6, !7, !8}
!6 = !{i32 0, !"air.vertex_input", !"air.location_index", i32 0, i32 1, !"air.arg_type_name", !"float2", !"air.arg_name", !"pos"}
!7 = !{i32 1, !"air.vertex_input", !"air.location_index", i32 1, i32 1, !"air.arg_type_name", !"float4", !"air.arg_name", !"col"}
!8 = !{i32 2, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"float4", !"air.arg_name", !"xf"}

!10 = !{ptr @fs_air_tex, !11, !12}
!11 = !{!40}
!12 = !{!41, !42, !43, !13, !14}
!13 = !{i32 3, !"air.texture", !"air.location_index", i32 0, i32 1, !"air.sample", !"air.arg_type_name", !"texture2d<float, sample>", !"air.arg_name", !"t"}
; (fs_air_ring's result is described as older libraries do, with no
; dual-source index after the colour number: SDL 3's, freemac 1.390)
!15 = !{!44}
!14 = !{i32 4, !"air.sampler", !"air.location_index", i32 0, i32 1, !"air.arg_type_name", !"sampler", !"air.arg_name", !"s"}

!20 = !{ptr @fs_air_lod, !11, !21}
!21 = !{!41, !42, !22}
!22 = !{i32 2, !"air.texture", !"air.location_index", i32 1, i32 1, !"air.sample", !"air.arg_type_name", !"texture2d<float, sample>", !"air.arg_name", !"t"}

!30 = !{ptr @fs_air_ring, !15, !31}
!31 = !{!41, !42, !43}

!40 = !{!"air.render_target", i32 0, i32 0, !"air.arg_type_name", !"float4", !"air.arg_name", !"color"}
!44 = !{!"air.render_target", i32 0, !"air.arg_type_name", !"float4", !"air.arg_name", !"color"}
!41 = !{i32 0, !"air.position", !"air.center", !"air.no_perspective", !"air.arg_type_name", !"float4", !"air.arg_name", !"position"}
!42 = !{i32 1, !"air.fragment_input", !"generated(2uvDv2_f)", !"air.center", !"air.perspective", !"air.arg_type_name", !"float2", !"air.arg_name", !"uv"}
!43 = !{i32 2, !"air.fragment_input", !"generated(3colDv4_f)", !"air.center", !"air.perspective", !"air.arg_type_name", !"float4", !"air.arg_name", !"col"}
!99 = !{i32 2, i32 6, i32 0}
