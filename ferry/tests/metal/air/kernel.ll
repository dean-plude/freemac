; SPDX-License-Identifier: GPL-3.0-or-later
; A compute kernel in the form a precompiled Metal library carries its
; shaders: LLVM IR with Metal's built-in functions as air.* calls and a
; description of the entry point's arguments in !air.kernel. Written by
; hand for Ferry's tests (tests/tools/make_metallib.py builds the
; .metallib); it is the equivalent of this Metal source:
;
;   kernel void k_wave(device float *out [[buffer(0)]], device const float *in [[buffer(1)]],
;                      uint2 gid [[thread_position_in_grid]], uint2 size [[threads_per_grid]]) {
;     uint i = gid.y * size.x + gid.x;
;     float v = in[i], acc = 0;
;     for (uint k = 0; k <= gid.x % 4; k++) acc += fract(v * 0.37 * float(k + 1));
;     out[i] = sqrt(fabs(v)) * 2 + clamp(acc, 0.25, 1.75) + fmax(float(gid.y) - 2, 0.0);
;   }
target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
target triple = "air64-apple-macosx14.0.0"

define void @k_wave(ptr addrspace(1) noundef %out, ptr addrspace(1) noundef %in, <2 x i32> noundef %gid,
                    <2 x i32> noundef %size) {
entry:
  %x = extractelement <2 x i32> %gid, i32 0
  %y = extractelement <2 x i32> %gid, i32 1
  %w = extractelement <2 x i32> %size, i32 0
  %row = mul i32 %y, %w
  %i = add i32 %row, %x
  %i64 = zext i32 %i to i64
  %src = getelementptr inbounds float, ptr addrspace(1) %in, i64 %i64
  %v = load float, ptr addrspace(1) %src, align 4
  %n = and i32 %x, 3
  br label %loop

loop:
  %k = phi i32 [ 0, %entry ], [ %k1, %loop ]
  %acc = phi float [ 0.0, %entry ], [ %acc1, %loop ]
  %k1 = add i32 %k, 1
  %kf = uitofp i32 %k1 to float
  %s = fmul float %v, 0x3FD7AE1480000000
  %s2 = fmul float %s, %kf
  %f = call float @air.fract.f32(float %s2)
  %acc1 = fadd float %acc, %f
  %more = icmp ule i32 %k1, %n
  br i1 %more, label %loop, label %done

done:
  %a = call float @air.fast_fabs.f32(float %v)
  %r = call float @air.fast_sqrt.f32(float %a)
  %r2 = fmul float %r, 2.0
  %c = call float @air.fast_clamp.f32(float %acc1, float 0.25, float 1.75)
  %yf = uitofp i32 %y to float
  %y2 = fsub float %yf, 2.0
  %mf = call float @air.fast_fmax.f32(float %y2, float 0.0)
  %t = fadd float %r2, %c
  %t2 = fadd float %t, %mf
  %dst = getelementptr inbounds float, ptr addrspace(1) %out, i64 %i64
  store float %t2, ptr addrspace(1) %dst, align 4
  ret void
}

declare float @air.fract.f32(float)
declare float @air.fast_fabs.f32(float)
declare float @air.fast_sqrt.f32(float)
declare float @air.fast_clamp.f32(float, float, float)
declare float @air.fast_fmax.f32(float, float)

!air.kernel = !{!0}
!air.version = !{!7}

!0 = !{ptr @k_wave, !1, !2}
!1 = !{}
!2 = !{!3, !4, !5, !6}
!3 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"out"}
!4 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"in"}
!5 = !{i32 2, !"air.thread_position_in_grid", !"air.arg_type_name", !"uint2", !"air.arg_name", !"gid"}
!6 = !{i32 3, !"air.threads_per_grid", !"air.arg_type_name", !"uint2", !"air.arg_name", !"size"}
!7 = !{i32 2, i32 6, i32 0}
