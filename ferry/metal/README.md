# Ferry's Metal

Metal.framework for Mac programs under Ferry, written from Apple's public
Metal documentation and the Metal Shading Language specification. Nothing
here comes from Apple's code, headers or frameworks.

It draws in software, on the processor, so a program that draws with Metal
works on any PC, with or without a graphics card. It is slower than a real
GPU, so it suits a program's windows and previews more than games.

## The parts

- **`ferry-mslc`** compiles Metal shader source (what a program passes to
  `newLibraryWithSource:`) to a small native library of x86-64 code, using
  this system's clang (its OpenCL C++ mode) and lld. The headers in `msl/`
  give the shading language's types and functions. A compiled shader is
  kept in `~/.cache/ferry/metal/`, so it is compiled once. When one doesn't
  compile, the error goes to the program as Metal's own, and the source is
  kept in `last-failed.metal` there.
- **`ferry-airc`** does the same for an app's precompiled shaders: a
  `.metallib`, built for Apple's GPUs, holds each shader as LLVM bitcode,
  and `ferry-airc` builds that bitcode again as x86-64 code, with the
  reflection the framework needs. It also notes which functions take
  derivatives or wait at barriers. It reads single texels and asks whether
  a texture, sampler or buffer was bound, as Java's 2D shaders do. Its
  results are kept in the same cache.
- **`fw/`** is the framework: the device, buffers, textures and samplers,
  shader libraries and functions with their reflection and function
  constants, render and compute pipelines, depth and stencil states,
  command queues and buffers, render, compute and blit encoders, argument
  encoders, and the drawables a `CAMetalLayer` gives out.
- **The renderer** (`fw/MTLRaster.c`) runs vertex functions, clips and
  rasterizes triangles, lines and points in tiles drawn side by side, runs
  fragment functions, then does the depth and stencil tests, blending and
  writes. Kernels run their threadgroups side by side. `fw/MTLFiber.c`
  gives each pixel of a 2x2 quad and each thread of a threadgroup a small
  stack of its own, so derivatives and threadgroup barriers work. A
  function that uses neither runs its pixels and threads one after another
  instead, which is much faster. A fragment function whose only exchange
  with its quad is for a texture sample's level also runs its pixels one
  after another, and draws a quad again with them waiting for each other
  only once a sample has needed its level; Qt's window shader samples that
  way over every pixel of a window.

A command buffer's work runs on its queue's own thread when it is
committed; `FERRY_METAL_SYNC=1` runs it inside `commit` instead, which
helps when looking for a bug. `FERRY_METAL_TIMES=1` prints how long each
command buffer took.

## When it is on

A program gets a Metal device when it links Metal.framework and not
OpenGL.framework: a program that links both (such as OBS Studio, VLC or a
Qt app) gets no device, so it keeps drawing with OpenGL, which is faster
here, unless it links MetalKit.framework too, as Neovide does: only a program
that draws with Metal links that. In a program that links neither, such as Python, the library asking for
the device decides the same way: Blender's `bpy` module links Metal and not
OpenGL, so it gets one, and its Workbench and EEVEE engines render with it,
EEVEE's shadows included. A library that links both, such as Java's 2D
drawing in a Java app like DBeaver, gets a device only when this system has
no OpenGL to draw with: Java tries Metal first, then OpenGL.
`FERRY_METAL=1` turns Metal on for any program, and `FERRY_METAL=0` turns it
off.

## On the graphics card (steps G1, G2 and G3, opt-in)

With `FERRY_METAL_GPU=1`, compute kernels and draws, whether built from
shader source or from a precompiled `.metallib`, run on the PC's graphics card through this system's Vulkan, instead
of on the processor. See the plan in `docs/ferry-gui.md` ("Metal on the
graphics card").

- **`ferry-gpuc`** translates a kernel, vertex function or fragment
  function for the card. `ferry-mslc` keeps the shader source it built next
  to the library (`.clcpp`), and `ferry-airc` keeps each precompiled
  module's rewritten LLVM IR (`.ir/mN.ll`: its `air.*` calls given bodies
  that call the same Metal.framework helpers the source path uses);
  `ferry-gpuc` builds either to LLVM IR with everything inlined into the
  entry point (a precompiled shader's constant samplers and tables become
  GLSL constants) and turns the function's wrapper
  into a GLSL shader, which `glslangValidator` (package `glslang-tools`)
  turns into SPIR-V. Every memory the function touches (a bound buffer,
  threadgroup memory, a local array, a vertex's results) becomes an array
  of 32-bit words addressed by byte, so its pointer arithmetic works as on
  the processor. Control flow is rebuilt as nested loops and blocks
  (Ramsey's "Beyond Relooper"), so threadgroup barriers inside loops work.
  A vertex function fetches its `[[stage_in]]` attributes itself, from the
  pipeline's vertex descriptor. Textures are sampled as Metal.framework
  samples them on the processor (the same addressing, filtering and level),
  each texel read with `texelFetch`, so a texture looks the same either way;
  derivatives (`dfdx`, `fwidth`, a sample's level) come from the 2x2 quad
  through Vulkan's quad operations. The result is kept in
  `~/.cache/ferry/metal/` beside the library; a function it can't translate
  gets a `.nogpu` note there with the reason.
- **`fw/MTLGpu.c`** picks the best Vulkan device (a discrete card, then one
  built in; Mesa's software Vulkan only with `FERRY_METAL_GPU=any`), lends
  each bound buffer's memory to the card (`VK_EXT_external_memory_host`, or
  a copy there and back where a driver lacks it, or with
  `FERRY_METAL_GPU_COPY=1`). A dispatch runs and is waited for. Draws into
  the same attachments are gathered into one Vulkan rendering pass (Vulkan
  1.3's dynamic rendering): the attachments and the textures the draws read
  go to the card when the pass starts, and the pass runs, and its pixels
  come back into the textures' memory, before any other command, so
  everything else in Metal sees them as before. `fw/MTLVk.h` declares the
  Vulkan it uses, from the specification; `tests/vkcheck.c` checks it
  against `<vulkan/vulkan_core.h>`.
- **What stays on the processor:** kernels that read or write textures;
  functions that take pointers kept in memory (argument buffers), use
  doubles, or call functions the translator doesn't know; a grid that isn't whole threadgroups in a kernel
  with a barrier; draws with a stencil attachment, multisampling, several
  viewports or layers, clip distances, alpha to coverage, a visibility
  result, textures other than 2D and 2D arrays (cubes, 3D) or formats the
  card path doesn't map yet, a texture that is also drawn into, writes to
  textures and `sample_compare` or `gather`; and everything when there is no
  Vulkan, no device or no `glslangValidator`. `FERRY_METAL_GPU_VERBOSE=1`
  says which functions ran on the card and why the others didn't.



- Ray tracing, mesh shaders, tile shaders and indirect command buffers.
- Barycentric coordinates in fragment functions, and BC (DXT) compressed
  textures being sampled (they can be copied).
- Argument buffers inside argument buffers, and resource heaps. An argument
  buffer itself works: a buffer argument whose struct has `[[id(n)]]`
  members gets its encoder from the function, laid out as the shader reads it
  (Blender keeps its samplers in one).
- Texture atomics work on 32-bit int and uint textures (1D, 2D, their
  arrays and 3D), at mip level 0.

Ferry notes each Metal call a program makes that isn't done yet, once, on
its standard error.

## Tests

`metal/tests/run.sh` checks the shader compiler and `metal/tests/gpu.sh`
the kernel translator. `tests/metal/gpu.m` runs four kernels on the
processor and, where Vulkan is installed, on the card, and both must give
the same results. `tests/metal/draw.m`,
`tests/metal/lanes.m` and `tests/metal/layer.m`, which `tests/run.sh` runs,
draw and compute with Metal and read back the results; `lanes.m` checks
functions that wait (derivatives, barriers over threadgroup memory) and
ones that don't.
