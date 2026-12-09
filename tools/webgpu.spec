# The WebGPU API as std.webgpu binds it: tools/gen_webgpu.mjs makes std/webgpu.marv and
# std/web/marvin_webgpu.mjs from this file. Names are those of webgpu.h (WGPU prefix added by
# the generator); the JavaScript names are the same in camelCase.
#
# enum NAME          values: Name jsString   (numbered from 1; 0 is "not set")
# flags NAME         values: Name bits
# struct NAME        fields: name kind [type]
#   kinds: str, bool, u32, i32, f32, f64, u64        as they are
#          u32z u64z f32z   0 means "not set" (the default of the API applies)
#          enum E, flags F, obj O (a handle, nil: not set), struct S (inline),
#          ptr S (a pointer to one S, nil: not set), arr KIND.. (count, then pointer)
#   a field line may end with  = jsName  when the JavaScript property has another name,
#   and a struct line with  ? field  : the JavaScript object is left out while that field is 0
# fn NAME(params) [-> kind] = JavaScript expression over the parameter names
#   parameter kinds as fields, and: bytes (a pointer and a size: NAME, NAME_size)

enum TextureFormat
  R8Unorm r8unorm
  R8Snorm r8snorm
  R8Uint r8uint
  R8Sint r8sint
  R16Uint r16uint
  R16Sint r16sint
  R16Float r16float
  RG8Unorm rg8unorm
  RG8Snorm rg8snorm
  RG8Uint rg8uint
  RG8Sint rg8sint
  R32Float r32float
  R32Uint r32uint
  R32Sint r32sint
  RG16Uint rg16uint
  RG16Sint rg16sint
  RG16Float rg16float
  RGBA8Unorm rgba8unorm
  RGBA8UnormSrgb rgba8unorm-srgb
  RGBA8Snorm rgba8snorm
  RGBA8Uint rgba8uint
  RGBA8Sint rgba8sint
  BGRA8Unorm bgra8unorm
  BGRA8UnormSrgb bgra8unorm-srgb
  RGB10A2Uint rgb10a2uint
  RGB10A2Unorm rgb10a2unorm
  RG11B10Ufloat rg11b10ufloat
  RGB9E5Ufloat rgb9e5ufloat
  RG32Float rg32float
  RG32Uint rg32uint
  RG32Sint rg32sint
  RGBA16Uint rgba16uint
  RGBA16Sint rgba16sint
  RGBA16Float rgba16float
  RGBA32Float rgba32float
  RGBA32Uint rgba32uint
  RGBA32Sint rgba32sint
  Stencil8 stencil8
  Depth16Unorm depth16unorm
  Depth24Plus depth24plus
  Depth24PlusStencil8 depth24plus-stencil8
  Depth32Float depth32float
  Depth32FloatStencil8 depth32float-stencil8
  BC1RGBAUnorm bc1-rgba-unorm
  BC1RGBAUnormSrgb bc1-rgba-unorm-srgb
  BC2RGBAUnorm bc2-rgba-unorm
  BC2RGBAUnormSrgb bc2-rgba-unorm-srgb
  BC3RGBAUnorm bc3-rgba-unorm
  BC3RGBAUnormSrgb bc3-rgba-unorm-srgb
  BC4RUnorm bc4-r-unorm
  BC4RSnorm bc4-r-snorm
  BC5RGUnorm bc5-rg-unorm
  BC5RGSnorm bc5-rg-snorm
  BC6HRGBUfloat bc6h-rgb-ufloat
  BC6HRGBFloat bc6h-rgb-float
  BC7RGBAUnorm bc7-rgba-unorm
  BC7RGBAUnormSrgb bc7-rgba-unorm-srgb
  ETC2RGB8Unorm etc2-rgb8unorm
  ETC2RGB8UnormSrgb etc2-rgb8unorm-srgb
  ETC2RGB8A1Unorm etc2-rgb8a1unorm
  ETC2RGB8A1UnormSrgb etc2-rgb8a1unorm-srgb
  ETC2RGBA8Unorm etc2-rgba8unorm
  ETC2RGBA8UnormSrgb etc2-rgba8unorm-srgb
  ASTC4x4Unorm astc-4x4-unorm
  ASTC4x4UnormSrgb astc-4x4-unorm-srgb
  ASTC8x8Unorm astc-8x8-unorm
  ASTC8x8UnormSrgb astc-8x8-unorm-srgb

enum TextureDimension
  1D 1d
  2D 2d
  3D 3d

enum TextureViewDimension
  1D 1d
  2D 2d
  2DArray 2d-array
  Cube cube
  CubeArray cube-array
  3D 3d

enum TextureAspect
  All all
  StencilOnly stencil-only
  DepthOnly depth-only

enum AddressMode
  ClampToEdge clamp-to-edge
  Repeat repeat
  MirrorRepeat mirror-repeat

enum FilterMode
  Nearest nearest
  Linear linear

enum MipmapFilterMode
  Nearest nearest
  Linear linear

enum CompareFunction
  Never never
  Less less
  Equal equal
  LessEqual less-equal
  Greater greater
  NotEqual not-equal
  GreaterEqual greater-equal
  Always always

enum BufferBindingType
  Uniform uniform
  Storage storage
  ReadOnlyStorage read-only-storage

enum SamplerBindingType
  Filtering filtering
  NonFiltering non-filtering
  Comparison comparison

enum TextureSampleType
  Float float
  UnfilterableFloat unfilterable-float
  Depth depth
  Sint sint
  Uint uint

enum StorageTextureAccess
  WriteOnly write-only
  ReadOnly read-only
  ReadWrite read-write

enum VertexFormat
  Uint8 uint8
  Uint8x2 uint8x2
  Uint8x4 uint8x4
  Sint8 sint8
  Sint8x2 sint8x2
  Sint8x4 sint8x4
  Unorm8 unorm8
  Unorm8x2 unorm8x2
  Unorm8x4 unorm8x4
  Snorm8 snorm8
  Snorm8x2 snorm8x2
  Snorm8x4 snorm8x4
  Uint16 uint16
  Uint16x2 uint16x2
  Uint16x4 uint16x4
  Sint16 sint16
  Sint16x2 sint16x2
  Sint16x4 sint16x4
  Unorm16 unorm16
  Unorm16x2 unorm16x2
  Unorm16x4 unorm16x4
  Snorm16 snorm16
  Snorm16x2 snorm16x2
  Snorm16x4 snorm16x4
  Float16 float16
  Float16x2 float16x2
  Float16x4 float16x4
  Float32 float32
  Float32x2 float32x2
  Float32x3 float32x3
  Float32x4 float32x4
  Uint32 uint32
  Uint32x2 uint32x2
  Uint32x3 uint32x3
  Uint32x4 uint32x4
  Sint32 sint32
  Sint32x2 sint32x2
  Sint32x3 sint32x3
  Sint32x4 sint32x4
  Unorm1010102 unorm10-10-10-2
  Unorm8x4BGRA unorm8x4-bgra

enum VertexStepMode
  Vertex vertex
  Instance instance

enum PrimitiveTopology
  PointList point-list
  LineList line-list
  LineStrip line-strip
  TriangleList triangle-list
  TriangleStrip triangle-strip

enum IndexFormat
  Uint16 uint16
  Uint32 uint32

enum FrontFace
  CCW ccw
  CW cw

enum CullMode
  None none
  Front front
  Back back

enum BlendFactor
  Zero zero
  One one
  Src src
  OneMinusSrc one-minus-src
  SrcAlpha src-alpha
  OneMinusSrcAlpha one-minus-src-alpha
  Dst dst
  OneMinusDst one-minus-dst
  DstAlpha dst-alpha
  OneMinusDstAlpha one-minus-dst-alpha
  SrcAlphaSaturated src-alpha-saturated
  Constant constant
  OneMinusConstant one-minus-constant

enum BlendOperation
  Add add
  Subtract subtract
  ReverseSubtract reverse-subtract
  Min min
  Max max

enum StencilOperation
  Keep keep
  Zero zero
  Replace replace
  Invert invert
  IncrementClamp increment-clamp
  DecrementClamp decrement-clamp
  IncrementWrap increment-wrap
  DecrementWrap decrement-wrap

enum LoadOp
  Load load
  Clear clear

enum StoreOp
  Store store
  Discard discard

enum QueryType
  Occlusion occlusion
  Timestamp timestamp

enum CompositeAlphaMode
  Opaque opaque
  Premultiplied premultiplied

enum BufferMapState
  Unmapped unmapped
  Pending pending
  Mapped mapped

flags BufferUsage
  MapRead 0x1
  MapWrite 0x2
  CopySrc 0x4
  CopyDst 0x8
  Index 0x10
  Vertex 0x20
  Uniform 0x40
  Storage 0x80
  Indirect 0x100
  QueryResolve 0x200

flags TextureUsage
  CopySrc 0x1
  CopyDst 0x2
  TextureBinding 0x4
  StorageBinding 0x8
  RenderAttachment 0x10

flags ShaderStage
  Vertex 0x1
  Fragment 0x2
  Compute 0x4

flags ColorWriteMask
  Red 0x1
  Green 0x2
  Blue 0x4
  Alpha 0x8
  All 0xF
  None 0x10

flags MapMode
  Read 0x1
  Write 0x2

struct Extent3D
  width u32
  height u32z
  depthOrArrayLayers u32z

struct Origin3D
  x u32
  y u32
  z u32

struct Color
  r f64
  g f64
  b f64
  a f64

struct BufferDescriptor
  label str
  usage flags BufferUsage
  size u64
  mappedAtCreation bool

struct TextureDescriptor
  label str
  usage flags TextureUsage
  dimension enum TextureDimension
  size struct Extent3D
  format enum TextureFormat
  mipLevelCount u32z
  sampleCount u32z
  viewFormats arr enum TextureFormat

struct TextureViewDescriptor
  label str
  format enum TextureFormat
  dimension enum TextureViewDimension
  baseMipLevel u32
  mipLevelCount u32z
  baseArrayLayer u32
  arrayLayerCount u32z
  aspect enum TextureAspect

struct SamplerDescriptor
  label str
  addressModeU enum AddressMode
  addressModeV enum AddressMode
  addressModeW enum AddressMode
  magFilter enum FilterMode
  minFilter enum FilterMode
  mipmapFilter enum MipmapFilterMode
  lodMinClamp f32
  lodMaxClamp f32z
  compare enum CompareFunction
  maxAnisotropy u32z

struct BufferBindingLayout ? type
  type enum BufferBindingType
  hasDynamicOffset bool
  minBindingSize u64z

struct SamplerBindingLayout ? type
  type enum SamplerBindingType

struct TextureBindingLayout ? sampleType
  sampleType enum TextureSampleType
  viewDimension enum TextureViewDimension
  multisampled bool

struct StorageTextureBindingLayout ? access
  access enum StorageTextureAccess
  format enum TextureFormat
  viewDimension enum TextureViewDimension

struct BindGroupLayoutEntry
  binding u32
  visibility flags ShaderStage
  buffer struct BufferBindingLayout
  sampler struct SamplerBindingLayout
  texture struct TextureBindingLayout
  storageTexture struct StorageTextureBindingLayout

struct BindGroupLayoutDescriptor
  label str
  entries arr struct BindGroupLayoutEntry

struct BindGroupEntry
  binding u32
  buffer obj Buffer
  offset u64
  size u64z
  sampler obj Sampler
  textureView obj TextureView

struct BindGroupDescriptor
  label str
  layout obj BindGroupLayout
  entries arr struct BindGroupEntry

struct PipelineLayoutDescriptor
  label str
  bindGroupLayouts arr obj BindGroupLayout

struct ShaderModuleDescriptor
  label str
  code str

struct ConstantEntry
  key str
  value f64

struct ComputeState
  module obj ShaderModule
  entryPoint str
  constants arr struct ConstantEntry

struct ComputePipelineDescriptor
  label str
  layout obj PipelineLayout
  compute struct ComputeState

struct VertexAttribute
  format enum VertexFormat
  offset u64
  shaderLocation u32

struct VertexBufferLayout
  stepMode enum VertexStepMode
  arrayStride u64
  attributes arr struct VertexAttribute

struct VertexState
  module obj ShaderModule
  entryPoint str
  constants arr struct ConstantEntry
  buffers arr struct VertexBufferLayout

struct BlendComponent
  operation enum BlendOperation
  srcFactor enum BlendFactor
  dstFactor enum BlendFactor

struct BlendState
  color struct BlendComponent
  alpha struct BlendComponent

struct ColorTargetState
  format enum TextureFormat
  blend ptr BlendState
  writeMask flags ColorWriteMask

struct FragmentState
  module obj ShaderModule
  entryPoint str
  constants arr struct ConstantEntry
  targets arr struct ColorTargetState

struct PrimitiveState
  topology enum PrimitiveTopology
  stripIndexFormat enum IndexFormat
  frontFace enum FrontFace
  cullMode enum CullMode
  unclippedDepth bool

struct StencilFaceState
  compare enum CompareFunction
  failOp enum StencilOperation
  depthFailOp enum StencilOperation
  passOp enum StencilOperation

struct DepthStencilState
  format enum TextureFormat
  depthWriteEnabled bool
  depthCompare enum CompareFunction
  stencilFront struct StencilFaceState
  stencilBack struct StencilFaceState
  stencilReadMask u32z
  stencilWriteMask u32z
  depthBias i32
  depthBiasSlopeScale f32
  depthBiasClamp f32

struct MultisampleState
  count u32z
  mask u32z
  alphaToCoverageEnabled bool

struct RenderPipelineDescriptor
  label str
  layout obj PipelineLayout
  vertex struct VertexState
  primitive struct PrimitiveState
  depthStencil ptr DepthStencilState
  multisample struct MultisampleState
  fragment ptr FragmentState

struct CommandEncoderDescriptor
  label str

struct RenderPassColorAttachment
  view obj TextureView
  depthSlice u32z
  resolveTarget obj TextureView
  loadOp enum LoadOp
  storeOp enum StoreOp
  clearValue struct Color

struct RenderPassDepthStencilAttachment
  view obj TextureView
  depthLoadOp enum LoadOp
  depthStoreOp enum StoreOp
  depthClearValue f32
  depthReadOnly bool
  stencilLoadOp enum LoadOp
  stencilStoreOp enum StoreOp
  stencilClearValue u32
  stencilReadOnly bool

struct RenderPassDescriptor
  label str
  colorAttachments arr struct RenderPassColorAttachment
  depthStencilAttachment ptr RenderPassDepthStencilAttachment
  occlusionQuerySet obj QuerySet

struct ComputePassDescriptor
  label str

struct TexelCopyBufferLayout
  offset u64
  bytesPerRow u32z
  rowsPerImage u32z

struct TexelCopyBufferInfo
  layout struct TexelCopyBufferLayout
  buffer obj Buffer

struct TexelCopyTextureInfo
  texture obj Texture
  mipLevel u32
  origin struct Origin3D
  aspect enum TextureAspect

struct SurfaceConfiguration
  device obj Device
  format enum TextureFormat
  usage flags TextureUsage
  alphaMode enum CompositeAlphaMode
  viewFormats arr enum TextureFormat

struct QuerySetDescriptor
  label str
  type enum QueryType
  count u32

# ---- the device, its queue and the canvas ----
fn GetDevice() -> obj Device = state.device
fn DeviceGetQueue(device obj Device) -> obj Queue = device.queue
fn GetSurface() -> obj Surface = surface()
fn GetPreferredCanvasFormat() -> enum TextureFormat = navigator.gpu.getPreferredCanvasFormat()
fn SurfaceConfigure(surface obj Surface, config ptr SurfaceConfiguration) = surface.configure(config)
fn SurfaceUnconfigure(surface obj Surface) = surface.unconfigure()
fn SurfaceGetCurrentTexture(surface obj Surface) -> obj Texture = surface.getCurrentTexture()
fn DeviceHasFeature(device obj Device, name str) -> bool = device.features.has(name)
fn DeviceGetLimit(device obj Device, name str) -> f64 = Number(device.limits[name] ?? -1)
fn DeviceDestroy(device obj Device) = device.destroy()

# ---- creating objects ----
fn DeviceCreateBuffer(device obj Device, descriptor ptr BufferDescriptor) -> obj Buffer = device.createBuffer(descriptor)
fn DeviceCreateTexture(device obj Device, descriptor ptr TextureDescriptor) -> obj Texture = device.createTexture(descriptor)
fn DeviceCreateSampler(device obj Device, descriptor ptr SamplerDescriptor) -> obj Sampler = device.createSampler(descriptor)
fn DeviceCreateBindGroupLayout(device obj Device, descriptor ptr BindGroupLayoutDescriptor) -> obj BindGroupLayout = device.createBindGroupLayout(descriptor)
fn DeviceCreatePipelineLayout(device obj Device, descriptor ptr PipelineLayoutDescriptor) -> obj PipelineLayout = device.createPipelineLayout(descriptor)
fn DeviceCreateBindGroup(device obj Device, descriptor ptr BindGroupDescriptor) -> obj BindGroup = device.createBindGroup(bindGroup(descriptor))
fn DeviceCreateShaderModule(device obj Device, descriptor ptr ShaderModuleDescriptor) -> obj ShaderModule = device.createShaderModule(descriptor)
fn DeviceCreateComputePipeline(device obj Device, descriptor ptr ComputePipelineDescriptor) -> obj ComputePipeline = device.createComputePipeline(autoLayout(descriptor))
fn DeviceCreateRenderPipeline(device obj Device, descriptor ptr RenderPipelineDescriptor) -> obj RenderPipeline = device.createRenderPipeline(autoLayout(descriptor))
fn DeviceCreateCommandEncoder(device obj Device, descriptor ptr CommandEncoderDescriptor) -> obj CommandEncoder = device.createCommandEncoder(descriptor)
fn DeviceCreateQuerySet(device obj Device, descriptor ptr QuerySetDescriptor) -> obj QuerySet = device.createQuerySet(descriptor)
fn TextureCreateView(texture obj Texture, descriptor ptr TextureViewDescriptor) -> obj TextureView = texture.createView(descriptor)
fn RenderPipelineGetBindGroupLayout(pipeline obj RenderPipeline, groupIndex u32) -> obj BindGroupLayout = pipeline.getBindGroupLayout(groupIndex)
fn ComputePipelineGetBindGroupLayout(pipeline obj ComputePipeline, groupIndex u32) -> obj BindGroupLayout = pipeline.getBindGroupLayout(groupIndex)

# ---- buffers and textures ----
fn BufferDestroy(buffer obj Buffer) = buffer.destroy()
fn BufferGetSize(buffer obj Buffer) -> f64 = buffer.size
fn BufferMapAsync(buffer obj Buffer, mode flags MapMode, offset u64, size u64z) = mapAsync(buffer, mode, offset, size)
fn BufferGetMapState(buffer obj Buffer) -> enum BufferMapState = buffer.mapState
fn BufferReadMapped(buffer obj Buffer, offset u64, data bytes) = HEAPU8().set(new Uint8Array(buffer.getMappedRange(offset, data_size)), data)
fn BufferWriteMapped(buffer obj Buffer, offset u64, data bytes) = new Uint8Array(buffer.getMappedRange(offset, data_size)).set(HEAPU8().subarray(data, data + data_size))
fn BufferUnmap(buffer obj Buffer) = buffer.unmap()
fn TextureDestroy(texture obj Texture) = texture.destroy()
fn TextureGetWidth(texture obj Texture) -> u32 = texture.width
fn TextureGetHeight(texture obj Texture) -> u32 = texture.height
fn TextureGetFormat(texture obj Texture) -> enum TextureFormat = texture.format
fn QuerySetDestroy(querySet obj QuerySet) = querySet.destroy()

# ---- the queue ----
fn QueueSubmit(queue obj Queue, commands arr obj CommandBuffer) = queue.submit(commands)
fn QueueWriteBuffer(queue obj Queue, buffer obj Buffer, bufferOffset u64, data bytes) = queue.writeBuffer(buffer, bufferOffset, HEAPU8(), data, data_size)
fn QueueWriteTexture(queue obj Queue, destination ptr TexelCopyTextureInfo, data bytes, dataLayout ptr TexelCopyBufferLayout, writeSize ptr Extent3D) = queue.writeTexture(destination, HEAPU8().subarray(data, data + data_size), dataLayout, writeSize)

# ---- recording commands ----
fn CommandEncoderBeginRenderPass(encoder obj CommandEncoder, descriptor ptr RenderPassDescriptor) -> obj RenderPassEncoder = encoder.beginRenderPass(descriptor)
fn CommandEncoderBeginComputePass(encoder obj CommandEncoder, descriptor ptr ComputePassDescriptor) -> obj ComputePassEncoder = encoder.beginComputePass(descriptor)
fn CommandEncoderCopyBufferToBuffer(encoder obj CommandEncoder, source obj Buffer, sourceOffset u64, destination obj Buffer, destinationOffset u64, size u64) = encoder.copyBufferToBuffer(source, sourceOffset, destination, destinationOffset, size)
fn CommandEncoderCopyBufferToTexture(encoder obj CommandEncoder, source ptr TexelCopyBufferInfo, destination ptr TexelCopyTextureInfo, copySize ptr Extent3D) = encoder.copyBufferToTexture(flatBuffer(source), destination, copySize)
fn CommandEncoderCopyTextureToBuffer(encoder obj CommandEncoder, source ptr TexelCopyTextureInfo, destination ptr TexelCopyBufferInfo, copySize ptr Extent3D) = encoder.copyTextureToBuffer(source, flatBuffer(destination), copySize)
fn CommandEncoderCopyTextureToTexture(encoder obj CommandEncoder, source ptr TexelCopyTextureInfo, destination ptr TexelCopyTextureInfo, copySize ptr Extent3D) = encoder.copyTextureToTexture(source, destination, copySize)
fn CommandEncoderClearBuffer(encoder obj CommandEncoder, buffer obj Buffer, offset u64, size u64z) = encoder.clearBuffer(buffer, offset, size)
fn CommandEncoderResolveQuerySet(encoder obj CommandEncoder, querySet obj QuerySet, firstQuery u32, queryCount u32, destination obj Buffer, destinationOffset u64) = encoder.resolveQuerySet(querySet, firstQuery, queryCount, destination, destinationOffset)
fn CommandEncoderFinish(encoder obj CommandEncoder) -> obj CommandBuffer = encoder.finish()

fn RenderPassEncoderSetPipeline(pass obj RenderPassEncoder, pipeline obj RenderPipeline) = pass.setPipeline(pipeline)
fn RenderPassEncoderSetBindGroup(pass obj RenderPassEncoder, groupIndex u32, group obj BindGroup, dynamicOffsets arr u32) = pass.setBindGroup(groupIndex, group, dynamicOffsets)
fn RenderPassEncoderSetVertexBuffer(pass obj RenderPassEncoder, slot u32, buffer obj Buffer, offset u64, size u64z) = pass.setVertexBuffer(slot, buffer, offset, size)
fn RenderPassEncoderSetIndexBuffer(pass obj RenderPassEncoder, buffer obj Buffer, format enum IndexFormat, offset u64, size u64z) = pass.setIndexBuffer(buffer, format, offset, size)
fn RenderPassEncoderDraw(pass obj RenderPassEncoder, vertexCount u32, instanceCount u32, firstVertex u32, firstInstance u32) = pass.draw(vertexCount, instanceCount, firstVertex, firstInstance)
fn RenderPassEncoderDrawIndexed(pass obj RenderPassEncoder, indexCount u32, instanceCount u32, firstIndex u32, baseVertex i32, firstInstance u32) = pass.drawIndexed(indexCount, instanceCount, firstIndex, baseVertex, firstInstance)
fn RenderPassEncoderDrawIndirect(pass obj RenderPassEncoder, indirectBuffer obj Buffer, indirectOffset u64) = pass.drawIndirect(indirectBuffer, indirectOffset)
fn RenderPassEncoderDrawIndexedIndirect(pass obj RenderPassEncoder, indirectBuffer obj Buffer, indirectOffset u64) = pass.drawIndexedIndirect(indirectBuffer, indirectOffset)
fn RenderPassEncoderSetViewport(pass obj RenderPassEncoder, x f32, y f32, width f32, height f32, minDepth f32, maxDepth f32) = pass.setViewport(x, y, width, height, minDepth, maxDepth)
fn RenderPassEncoderSetScissorRect(pass obj RenderPassEncoder, x u32, y u32, width u32, height u32) = pass.setScissorRect(x, y, width, height)
fn RenderPassEncoderSetBlendConstant(pass obj RenderPassEncoder, color ptr Color) = pass.setBlendConstant(color)
fn RenderPassEncoderSetStencilReference(pass obj RenderPassEncoder, reference u32) = pass.setStencilReference(reference)
fn RenderPassEncoderBeginOcclusionQuery(pass obj RenderPassEncoder, queryIndex u32) = pass.beginOcclusionQuery(queryIndex)
fn RenderPassEncoderEndOcclusionQuery(pass obj RenderPassEncoder) = pass.endOcclusionQuery()
fn RenderPassEncoderEnd(pass obj RenderPassEncoder) = pass.end()

fn ComputePassEncoderSetPipeline(pass obj ComputePassEncoder, pipeline obj ComputePipeline) = pass.setPipeline(pipeline)
fn ComputePassEncoderSetBindGroup(pass obj ComputePassEncoder, groupIndex u32, group obj BindGroup, dynamicOffsets arr u32) = pass.setBindGroup(groupIndex, group, dynamicOffsets)
fn ComputePassEncoderDispatchWorkgroups(pass obj ComputePassEncoder, x u32, y u32, z u32) = pass.dispatchWorkgroups(x, y, z)
fn ComputePassEncoderDispatchWorkgroupsIndirect(pass obj ComputePassEncoder, indirectBuffer obj Buffer, indirectOffset u64) = pass.dispatchWorkgroupsIndirect(indirectBuffer, indirectOffset)
fn ComputePassEncoderEnd(pass obj ComputePassEncoder) = pass.end()

# ---- errors ----
fn GetLastError(data bytes) -> u32 = lastError(data, data_size)
