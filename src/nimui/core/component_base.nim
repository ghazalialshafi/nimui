## Canonical ComponentBase and Component definitions.

import ../backend/backend_select
import std/[options, tables, strutils, hashes]
import ../geom/point
import ../geom/rectangle
import ../util/variant
import ../util/text_span
export variant
import ../util/event_map
import ../validation/invalidation_flags
import ../validation/validation_manager
import ../styles/style
when rendererDom:
  type
    ImageBuffer* = ref object of RootObj   ## DOM backend: an image source (url) plus intrinsic size
      url*: string
      w*, h*: int
else:
  from pixie import nil
  type ImageBuffer* = pixie.Image          ## pixie backend: the decoded raster
import ../backend/font_data
import ../backend/text_field
import ../assets/font_info
import ../assets/image_info
import ../events/ui_event
import ../events/mouse_event
import ../events/keyboard_event
import ../events/animation_event
import ./component_root
export component_root
import ../events/event_type
import ../behaviours/behaviour
import ../behaviours/behaviours
import ../behaviours/default_behaviour
import ../behaviours/value_behaviour
import ../behaviours/data_behaviour
export data_behaviour
export value_behaviour
export default_behaviour

# Tooltip manager forward contract
type
  IToolTipManager* = ref object of RootObj

var gToolTipManager*: IToolTipManager = nil
## closure hooks installed by the tooltip manager (a plain `method` override did not dispatch reliably
## across this module boundary)
var gToolTipRegisterHook*: proc(comp: RootRef, tipData: Variant, renderer: RootRef) {.closure.} = nil
var gToolTipUnregisterHook*: proc(comp: RootRef) {.closure.} = nil
var gToolTipRendererHook*: proc(comp: RootRef, renderer: RootRef) {.closure.} = nil

method registerTooltip*(mgr: IToolTipManager, comp: RootRef, tipData: Variant, renderer: RootRef = nil) {.base.} = discard
method unregisterTooltip*(mgr: IToolTipManager, comp: RootRef) {.base.} = discard
method updateTooltipRenderer*(mgr: IToolTipManager, comp: RootRef, renderer: RootRef) {.base.} = discard

type
  ComponentBase* = ref object of ComponentRoot
    id*: string
    classes*: seq[string]
    # style-cache chain id (see composite_style_sheet.chainId): what it was computed from, so it can be re-validated without allocating
    skChain*, skParent*: int
    skId*: string
    skClasses*: seq[string]
    nodeName*: string
    className*: string
    claimsDrag*: proc(screenX, screenY: float): bool {.closure.}   ## true when a press at this point starts a drag the component handles itself (scroll views then do not take it for drag-scrolling)
    backendData*: RootRef           ## opaque per-component slot owned by the active backend (DOM nodes, ...)
    parentComponent*: Component
    childComponents*: seq[Component]
    isDisposed*: bool
    isInitialized*: bool
    native*: bool
    hasNativeEntry*: bool
    animatable*: bool

    # Content
    textVal*: string
    valueVal*: Variant

    # Geometry & Bounds
    left*, top*: float
    userWidth*, userHeight*: Option[float]       # explicitly assigned (Haxe _width/_height)
    compWidth*, compHeight*: Option[float]       # resolved size (Haxe _componentWidth/_componentHeight)
    actualWidth*, actualHeight*: Option[float]   # last size reported to the backend
    percentWidthVal*, percentHeightVal*: Option[float]
    cachedPercentWidth*, cachedPercentHeight*: Option[float]
    scaleX*, scaleY*: float
    componentClipRect*: Rectangle
    cachedScreenBounds*: Rectangle

    # Styling & Layout
    style*: Style
    customStyleRaw*: Style   # nil until something is overridden (a Style has ~70 Option fields: not allocated per component); use `customStyle` to read/write
    layoutLocked*: bool
    includeInLayout*: bool

    # Validation
    invalidationFlags*: InvalidationFlags
    delayedInvalidationFlags*: InvalidationFlags
    isAllInvalid*: bool
    isValidating*: bool
    invalidateCount*: int

    # Behaviours & Events
    behaviours*: Behaviours
    events*: EventMap
    disabledEvents*: EventMap
    pausedEvents: seq[string]
    interactivityDisabled*: bool
    interactivityDisabledCounter*: int

    # Displays

  TextDisplayData* = object
    text*: string
    multiline*: bool
    wordWrap*: bool
    selectable*: bool

  TextInputData* = object
    password*: bool
    readOnly*: bool
    hscrollPos*, hscrollMax*, hscrollPageSize*: float
    vscrollPos*, vscrollMax*, vscrollPageSize*, vscrollPageStep*: float
    vscrollNativeWheel*: bool
    styleSpans*: seq[TextSpan]       ## see util/text_span (syntax highlighting)
    styleSpansRev*: int              ## bumped by setStyleSpans (backends rebuild their layer only when it changes)
    onScrollCallback*: proc() {.closure.}
    onChangedCallback*: proc() {.closure.}

  TextBase* = ref object of RootObj
    parentComponent*: Component
    depth*: int
    displayData*: TextDisplayData
    inputData*: TextInputData
    textVal*: string
    leftVal*, topVal*, widthVal*, heightVal*: float
    textWidthVal*, textHeightVal*: float
    textStyleVal*: Style
    fontInfo*: FontInfo
    # validation state (Haxe TextDisplay / TextInput)
    invFlags*: InvalidationFlags
    isAllInvalid*: bool
    isValidating*: bool
    # implementation state (TextDisplayImpl / TextInputImpl)
    implFont*: FontData
    implFontSize*: float
    implColor*: int
    implBackgroundColor*: int
    implTextAlign*: string
    implFontCss*: string            ## DOM backend: CSS font shorthand for measuring/rendering
    lines*: seq[string]
    renderCache*: RootRef           ## opaque slot owned by the raster backend (cached rendered text)

  TextDisplay* = ref object of TextBase

  TextInput* = ref object of TextBase
    backendData*: RootRef           ## opaque per-component slot owned by the active backend (DOM state, ...)
    tf*: TextField
    implFontName*: string
    htmlTextVal*: string

  ImageBase* = ref object of RootObj
    parentComponent*: Component
    depth*: int
    aspectRatio*: float
    leftVal*, topVal*: float
    imageWidthVal*, imageHeightVal*: float
    imageInfoVal*: ImageInfo
    imageClipRect*: Rectangle
    invFlags*: InvalidationFlags
    isAllInvalid*: bool
    isValidating*: bool
    # implementation state (ImageDisplayImpl)
    buffer*: ImageBuffer
    isSubImage*: bool
    sx*, sy*, sw*, sh*: float
    tintSrc*, tintBuf*: ImageBuffer    # cached result of a `filter: tint(...)` on the source buffer
    tintKey*: string

  ImageDisplay* = ref object of ImageBase

  Layout* = ref object of RootObj
    component*: Component

  CompositeBuilder* = ref object of RootObj
    component*: Component

  LayoutFactory* = proc(): Layout {.closure.}
  BuilderFactory* = proc(c: Component): CompositeBuilder {.closure.}

  Component* = ref object of ComponentBase
    # Construction & Layout
    textDisplay*: TextDisplay
    textInput*: TextInput
    imageDisplay*: ImageDisplay
    layoutVal*: Layout
    layoutFactory*: LayoutFactory
    compositeBuilder*: CompositeBuilder
    compositeBuilderFactory*: BuilderFactory
    componentTabIndex*: int

    # Styling & Theming
    styleSheet*: RootRef   # local StyleSheet (see styles/style_sheet)
    styleNames*: string
    styleNamesList*: seq[string]
    styleString*: string
    cascadeActive*: bool

    # Animations & Transitions (Animation lives in styles/animation; held as RootRef)
    componentAnimation*: RootRef
    animGet*: proc(name: string): Option[float] {.closure.}      ## custom animatable float properties (e.g. Switch `pos`)
    animSet*: proc(name: string, v: float): bool {.closure.}
    pauseAnimationStyleChanges*: bool

    # Event handler properties (registered through the onXxx= setters in core/component)
    onClickFn*, onMouseOverFn*, onMouseOutFn*, onDblClickFn*, onRightClickFn*: proc(e: MouseEvent) {.closure.}
    onMouseDownFn*, onMouseUpFn*, onMouseMoveFn*, onMouseWheelFn*: proc(e: MouseEvent) {.closure.}
    onRightMouseDownFn*, onRightMouseUpFn*: proc(e: MouseEvent) {.closure.}
    onKeyDownFn*, onKeyUpFn*: proc(e: KeyboardEvent) {.closure.}
    onChangeFn*: proc(e: UIEvent) {.closure.}
    onAnimationStartFn*, onAnimationFrameFn*, onAnimationEndFn*: proc(e: AnimationEvent) {.closure.}

    # Lifecycle & display tree state
    hidden*: bool
    # input state (backend/input_impl)
    mouseOverFlag*, mouseDownFlag*: bool
    lastClickTime*, lastClickTimeDiff*, lastClickX*, lastClickY*: float
    lastMouseX*, lastMouseY*: float
    invalidateRecursivelyOnShow*: bool
    initialSizeApplied*: bool
    stylePercentWidth*, stylePercentHeight*: bool   ## percent size currently comes from style (not user code)
    userData*: Variant

# Variant helpers for Component without circular imports
# (the single toVariant(Component) converter lives in util/variant.nim)

proc customStyle*(c: ComponentBase): Style =
  ## the component's own style overrides, allocated on first use
  if c.customStyleRaw.isNil: c.customStyleRaw = newStyle()
  c.customStyleRaw
proc `customStyle=`*(c: ComponentBase, s: Style) {.inline.} = c.customStyleRaw = s

proc toComponent*(v: Variant): Component {.inline.} =
  if v.kind == vkComponent and not v.compRef.isNil:
    Component(v.compRef)
  else:
    nil

# Typed accessors for behaviours (they hold ComponentRoot to avoid import cycles)
proc component*(b: Behaviour): Component {.inline.} = Component(b.componentRef)
proc `component=`*(b: Behaviour, c: ComponentRoot) {.inline.} = b.componentRef = c
proc component*(b: Behaviours): Component {.inline.} = Component(b.componentRef)
proc `component=`*(b: Behaviours, c: ComponentRoot) {.inline.} = b.componentRef = c

# Typed accessors for events (events hold ComponentRoot to avoid import cycles)
proc target*(e: UIEvent): Component {.inline.} = Component(e.targetRef)
proc `target=`*(e: UIEvent, c: ComponentRoot) {.inline.} = e.targetRef = c
proc relatedComponent*(e: UIEvent): Component {.inline.} = Component(e.relatedComponentRef)
proc `relatedComponent=`*(e: UIEvent, c: ComponentRoot) {.inline.} = e.relatedComponentRef = c

method dispatchEvent*(self: ComponentBase, event: UIEvent) =
  discard

# Forward Declarations
proc isComponentInvalid*(self: ComponentBase, flag: InvalidationFlag): bool {.inline.}

method invalidateComponent*(self: ComponentBase, flag: InvalidationFlag = InvalidationFlag.All, recursive: bool = false)
method invalidateComponentLayout*(self: ComponentBase, recursive: bool = false)
proc invalidateComponentPosition*(self: ComponentBase, recursive: bool = false)
proc invalidateComponentDisplay*(self: ComponentBase, recursive: bool = false)
method invalidateComponentData*(self: ComponentBase, recursive: bool = false)
proc invalidateComponentStyle*(self: ComponentBase, force: bool = false, recursive: bool = false)
method validateComponent*(self: ComponentBase, nextFrame: bool = true)
proc dispatch*[T: UIEvent](self: ComponentBase, event: T, target: ComponentRoot = nil)
proc disableInteractivity*(c: Component, disable: bool, recursive: bool = true, updateStyle: bool = false, force: bool = false)

# Constructor
proc initComponentBase*(self: ComponentBase) =
  self.id = ""
  self.classes = @[]
  self.nodeName = "component"
  self.className = "Component"
  self.childComponents = @[]
  self.depth = -1
  self.componentReady = false
  self.isDisposed = false
  self.isInitialized = false
  self.native = false
  self.hasNativeEntry = false
  self.animatable = true
  self.includeInLayout = true
  self.scaleX = 1.0
  self.scaleY = 1.0
  self.textVal = ""
  self.valueVal = newVariant()
  self.events = newEventMap()
  self.disabledEvents = newEventMap()
  self.pausedEvents = @[]
  self.isAllInvalid = true
  self.delayedInvalidationFlags = InvalidationNone
  self.isAllInvalid = true
  self.isValidating = false
  self.invalidateCount = 0
  self.interactivityDisabled = false
  self.interactivityDisabledCounter = 0
  self.cachedScreenBounds = newRectangle()

  self.behaviours = newBehaviours(Component(self))

# Class List & Selectors
proc hasClass*(c: ComponentBase, name: string): bool =
  if c.isNil or name.len == 0: return false
  name in c.classes

proc addClass*(c: ComponentBase, name: string, invalidate: bool = true, recursive: bool = false) =
  if c.isNil or name.len == 0: return
  if name notin c.classes:
    c.classes.add(name)
    if invalidate:
      c.invalidateComponentStyle()

  if recursive:
    for child in c.childComponents:
      child.addClass(name, invalidate, recursive)

proc removeClass*(c: ComponentBase, name: string, invalidate: bool = true, recursive: bool = false) =
  if c.isNil or name.len == 0: return
  let idx = c.classes.find(name)
  if idx != -1:
    c.classes.delete(idx)
    if invalidate:
      c.invalidateComponentStyle()

  if recursive:
    for child in c.childComponents:
      child.removeClass(name, invalidate, recursive)

proc removeClasses*(c: ComponentBase, names: openArray[string], invalidate: bool = true, recursive: bool = false) =
  var changed = false
  for n in names:
    let idx = c.classes.find(n)
    if idx != -1:
      c.classes.delete(idx)
      changed = true
  if changed and invalidate:
    c.invalidateComponentStyle()

  if recursive:
    for child in c.childComponents:
      child.removeClasses(names, invalidate, recursive)

proc swapClass*(c: ComponentBase, addClassName, removeClassName: string, invalidate: bool = true, recursive: bool = false) =
  var changed = false
  if removeClassName.len > 0:
    let idx = c.classes.find(removeClassName)
    if idx != -1:
      c.classes.delete(idx)
      changed = true
  if addClassName.len > 0 and addClassName notin c.classes:
    c.classes.add(addClassName)
    changed = true
  if changed and invalidate:
    c.invalidateComponentStyle()

  if recursive:
    for child in c.childComponents:
      child.swapClass(addClassName, removeClassName, invalidate, recursive)

# Default Behaviours
type
  ComponentTextBehaviour* = ref object of DefaultBehaviour

  ComponentDisabledBehaviour* = ref object of DefaultBehaviour

  ComponentValueBehaviour* = ref object of ValueBehaviour

  ComponentToolTipBehaviour* = ref object of DataBehaviour

  ComponentToolTipRendererBehaviour* = ref object of DataBehaviour

method set*(self: ComponentTextBehaviour, value: Variant) =
  if value == self.value: return
  self.value = value
  procCall self.DefaultBehaviour.set(value)

method set*(self: ComponentDisabledBehaviour, value: Variant) =
  if value == self.value: return
  self.value = value
  if not value.isNull:
    Component(self.component).disableInteractivity(value.toBool(), true, true)

method get*(self: ComponentDisabledBehaviour): Variant =
  toVariant(ComponentBase(self.component).hasClass(":disabled"))

method set*(self: ComponentValueBehaviour, value: Variant) =
  if value == self.value: return
  self.value = value
  Component(self.component).textVal = value.toString()

method get*(self: ComponentValueBehaviour): Variant =
  self.value

method validateData*(self: ComponentToolTipBehaviour) =
  if gToolTipRegisterHook.isNil: return
  if self.value.isNull:
    gToolTipUnregisterHook(self.component)
  else:
    gToolTipRegisterHook(self.component, self.value, nil)

method validateData*(self: ComponentToolTipRendererBehaviour) =
  if gToolTipRendererHook.isNil: return
  if self.value.isNull:
    gToolTipRendererHook(self.component, nil)
  else:
    gToolTipRendererHook(self.component, self.value.toComponent())


proc registerComponentBehaviours*(self: ComponentBase) =
  if not hasBase():       # the base behaviours are shared by all components (see behaviours.registerBase)
    registerBase("text", proc(c: ComponentRoot): Behaviour =
      let b = ComponentTextBehaviour(); b.initBehaviour(c); b)
    registerBase("disabled", proc(c: ComponentRoot): Behaviour =
      let b = ComponentDisabledBehaviour(); b.initBehaviour(c); b.value = toVariant(false); b, toVariant(false))
    registerBase("value", proc(c: ComponentRoot): Behaviour =
      let b = ComponentValueBehaviour(); b.initBehaviour(c); b)
    registerBase("tooltip", proc(c: ComponentRoot): Behaviour =
      let b = ComponentToolTipBehaviour(); b.initBehaviour(c); b)
    registerBase("tooltipRenderer", proc(c: ComponentRoot): Behaviour =
      let b = ComponentToolTipRendererBehaviour(); b.initBehaviour(c); b)
  self.behaviours.useBase()

# Properties
proc text*(self: ComponentBase): string =
  self.behaviours.get("text").toString()

proc `text=`*(self: ComponentBase, value: string) =
  self.textVal = value
  self.behaviours.set("text", toVariant(value))

proc value*(self: ComponentBase): Variant =
  self.behaviours.get("value")

proc `value=`*(self: ComponentBase, value: Variant) =
  self.valueVal = value
  self.behaviours.set("value", value)

proc disabled*(self: ComponentBase): bool =
  self.behaviours.get("disabled").toBool()

proc `disabled=`*(self: ComponentBase, value: bool) =
  self.behaviours.set("disabled", toVariant(value))

proc isReady*(self: ComponentBase): bool {.inline.} =
  self.componentReady

# Display Tree
proc numComponents*(self: ComponentBase): int {.inline.} =
  self.childComponents.len

proc containsComponent*(self: ComponentBase, child: Component): bool =
  child in self.childComponents

proc getComponentIndex*(self: ComponentBase, child: Component): int =
  self.childComponents.find(child)

proc setComponentIndex*(self: ComponentBase, child: Component, index: int) =
  let curIdx = self.childComponents.find(child)
  if curIdx != -1 and curIdx != index and index >= 0 and index < self.childComponents.len:
    self.childComponents.delete(curIdx)
    self.childComponents.insert(child, index)
    self.invalidateComponentLayout()

proc addComponent*(self: ComponentBase, child: Component): Component =
  if child.isNil or child in self.childComponents:
    return child
  child.parentComponent = Component(self)
  self.childComponents.add(child)
  child.depth = self.depth + 1
  self.invalidateComponentLayout()
  child

proc addComponentAt*(self: ComponentBase, child: Component, index: int): Component =
  if child.isNil: return child
  let curIdx = self.childComponents.find(child)
  if curIdx != -1:
    self.childComponents.delete(curIdx)
  child.parentComponent = Component(self)
  let clampedIndex = clamp(index, 0, self.childComponents.len)
  self.childComponents.insert(child, clampedIndex)
  child.depth = self.depth + 1
  self.invalidateComponentLayout()
  child

proc removeComponent*(self: ComponentBase, child: Component, dispose: bool = true, invalidate: bool = true): Component =
  let idx = self.childComponents.find(child)
  if idx != -1:
    self.childComponents.delete(idx)
    child.parentComponent = nil
    if invalidate:
      self.invalidateComponentLayout()
  child

proc removeComponentAt*(self: ComponentBase, index: int, dispose: bool = true, invalidate: bool = true): Component =
  if index >= 0 and index < self.childComponents.len:
    let child = self.childComponents[index]
    return self.removeComponent(child, dispose, invalidate)
  nil

proc moveComponentToBack*(self: ComponentBase) =
  if not self.parentComponent.isNil and self.parentComponent.numComponents > 1:
    self.parentComponent.setComponentIndex(Component(self), 0)

proc moveComponentToFront*(self: ComponentBase) =
  if not self.parentComponent.isNil and self.parentComponent.numComponents > 1:
    self.parentComponent.setComponentIndex(Component(self), self.parentComponent.numComponents - 1)

# Geometry ---------------------------------------------------------------
proc resizeComponent*(self: ComponentBase, w, h: Option[float]) =
  var inv = false
  if w.isSome and self.compWidth != w: self.compWidth = w; inv = true
  if h.isSome and self.compHeight != h: self.compHeight = h; inv = true
  if inv and not self.isComponentInvalid(InvalidationFlag.Layout):
    self.invalidateComponentLayout()

proc resizeComponent*(self: ComponentBase, w, h: float) {.inline.} =
  self.resizeComponent(some(w), some(h))

proc componentWidth*(self: ComponentBase): float {.inline.} = self.compWidth.get(0.0)
proc componentHeight*(self: ComponentBase): float {.inline.} = self.compHeight.get(0.0)
proc `componentWidth=`*(self: ComponentBase, v: float) = self.resizeComponent(some(v), none(float))
proc `componentHeight=`*(self: ComponentBase, v: float) = self.resizeComponent(none(float), some(v))

proc width*(self: ComponentBase): float {.inline.} = self.componentWidth()
proc height*(self: ComponentBase): float {.inline.} = self.componentHeight()

proc `width=`*(self: ComponentBase, v: float) =
  if self.userWidth.isSome and self.userWidth.get() == v: return
  self.userWidth = some(v)
  self.componentWidth = v

proc `height=`*(self: ComponentBase, v: float) =
  if self.userHeight.isSome and self.userHeight.get() == v: return
  self.userHeight = some(v)
  self.componentHeight = v

proc clearWidth*(self: ComponentBase) =
  self.userWidth = none(float); self.compWidth = none(float); self.invalidateComponentLayout()
proc clearHeight*(self: ComponentBase) =
  self.userHeight = none(float); self.compHeight = none(float); self.invalidateComponentLayout()

when defined(js):
  # layouts read these for every child on every pass; `result = field` deep-copies the Option on the JS target,
  # so hand out the stored (immutable-by-convention) value itself
  proc percentWidth*(self: ComponentBase): Option[float] =
    {.emit: "`result` = `self`.percentWidthVal;".}
  proc percentHeight*(self: ComponentBase): Option[float] =
    {.emit: "`result` = `self`.percentHeightVal;".}
else:
  proc percentWidth*(self: ComponentBase): Option[float] {.inline.} = self.percentWidthVal
  proc percentHeight*(self: ComponentBase): Option[float] {.inline.} = self.percentHeightVal

proc `percentWidth=`*(self: ComponentBase, v: Option[float]) =
  if self.percentWidthVal == v: return
  self.percentWidthVal = v
  if not self.parentComponent.isNil: self.parentComponent.invalidateComponentLayout()
proc `percentWidth=`*(self: ComponentBase, v: float) {.inline.} = self.percentWidth = some(v)
proc `percentHeight=`*(self: ComponentBase, v: Option[float]) =
  if self.percentHeightVal == v: return
  self.percentHeightVal = v
  if not self.parentComponent.isNil: self.parentComponent.invalidateComponentLayout()
proc `percentHeight=`*(self: ComponentBase, v: float) {.inline.} = self.percentHeight = some(v)

proc autoWidth*(self: ComponentBase): bool =
  if self.percentWidthVal.isSome or self.userWidth.isSome: return false
  if self.style.isNil: return true
  self.style.autoWidth.get(false)

proc autoHeight*(self: ComponentBase): bool =
  if self.percentHeightVal.isSome or self.userHeight.isSome or self.style.isNil: return false
  self.style.autoHeight.get(false)

proc cachePercentSizes*(self: ComponentBase, clearExisting: bool = true) =
  if self.percentWidthVal.isSome:
    self.cachedPercentWidth = self.percentWidthVal
    if clearExisting: self.percentWidthVal = none(float)
  if self.percentHeightVal.isSome:
    self.cachedPercentHeight = self.percentHeightVal
    if clearExisting: self.percentHeightVal = none(float)

proc restorePercentSizes*(self: ComponentBase) =
  if self.cachedPercentWidth.isSome: self.percentWidth = self.cachedPercentWidth
  if self.cachedPercentHeight.isSome: self.percentHeight = self.cachedPercentHeight

proc moveComponent*(self: ComponentBase, l, t: Option[float]) =
  var inv = false
  if l.isSome and self.left != l.get(): self.left = l.get(); inv = true
  if t.isSome and self.top != t.get(): self.top = t.get(); inv = true
  if inv and not self.isComponentInvalid(InvalidationFlag.Position):
    self.invalidateComponentPosition()

proc moveComponent*(self: ComponentBase, l, t: float) {.inline.} =
  self.moveComponent(some(l), some(t))

proc screenLeft*(self: ComponentBase): float =
  var pos = self.left
  var cur = self.parentComponent
  while not cur.isNil:
    pos += cur.left
    cur = cur.parentComponent
  pos

proc screenTop*(self: ComponentBase): float =
  var pos = self.top
  var cur = self.parentComponent
  while not cur.isNil:
    pos += cur.top
    cur = cur.parentComponent
  pos

proc screenBounds*(self: ComponentBase): Rectangle =
  if self.cachedScreenBounds.isNil: self.cachedScreenBounds = Rectangle()
  self.cachedScreenBounds.set(self.screenLeft(), self.screenTop(), self.width(), self.height())
  self.cachedScreenBounds

proc hitTest*(self: ComponentBase, x, y: float): bool =
  let bounds = self.screenBounds()
  bounds.containsPoint(x, y)

# Event Dispatch
proc registerEvent*[T: UIEvent](self: ComponentBase, `type`: EventType[T], listener: proc(e: T) {.closure.}, priority: int = 0) =
  discard self.events.add(`type`, listener, priority)

proc hasEvent*[T: UIEvent](self: ComponentBase, `type`: EventType[T]): bool =
  self.events.listenerCount(`type`) > 0

proc hasEvent*[T: UIEvent](self: ComponentBase, `type`: EventType[T], listener: proc(e: T) {.closure.}): bool =
  ## listener-aware variant (Haxe: hasEvent(type, listener)); the one-argument form only tests for any listener
  self.events.has(`type`, listener)

proc unregisterEvent*[T: UIEvent](self: ComponentBase, `type`: EventType[T], listener: proc(e: T) {.closure.}) =
  discard self.events.remove(`type`, listener)

const InteractiveEventNames = ["mousemove", "mouseover", "mouseout", "mousedown", "mouseup",
                               "mousewheel", "click", "doubleclick", "keydown", "keyup"]

proc isInteractiveEvent*(name: string): bool =
  ## Haxe ComponentBase.INTERACTIVE_EVENTS
  name in InteractiveEventNames

proc dispatch*[T: UIEvent](self: ComponentBase, event: T, target: ComponentRoot = nil) =
  if self.pausedEvents.contains(event.`type`):
    return
  let actualTarget: ComponentRoot = if target.isNil: ComponentRoot(self) else: target
  # Haxe moves a disabled component's interactive listeners into `_disabledEvents`, so none of them
  # fire while it is disabled (the event still bubbles to the parent).
  if not (self.interactivityDisabled and isInteractiveEvent(event.`type`)):
    self.events.invoke(EventType[T](event.`type`), event, actualTarget)
  if event.bubble and not event.canceled and not self.parentComponent.isNil:
    self.parentComponent.dispatch(event, actualTarget)

proc disableInteractivity*(c: Component, disable: bool, recursive: bool = true, updateStyle: bool = false, force: bool = false) =
  ## Haxe ComponentBase.disableInteractivity: counter based (a component stays disabled while anything disables it),
  ## recursive (the inner parts of composite components like switches, steppers or drop-downs are disabled too, which is
  ## what their `:disabled` css rules are for) and optionally updating the `:disabled` class.
  if force: c.interactivityDisabledCounter = 0
  if disable: inc c.interactivityDisabledCounter else: dec c.interactivityDisabledCounter
  if c.interactivityDisabledCounter > 0 and not c.interactivityDisabled:
    c.interactivityDisabled = true
    if updateStyle: c.swapClass(":disabled", ":hover")
    c.dispatch(newUIEvent(EventDisabled))
  elif c.interactivityDisabledCounter < 1 and c.interactivityDisabled:
    c.interactivityDisabled = false
    if updateStyle: c.removeClass(":disabled")
    c.dispatch(newUIEvent(EventEnabled))
  if recursive:
    for ch in c.childComponents: ch.disableInteractivity(disable, recursive, updateStyle)


# Invalidation Passes
proc isComponentInvalid*(self: ComponentBase, flag: InvalidationFlag): bool {.inline.} =
  self.isAllInvalid or (flag in self.invalidationFlags)

proc isComponentInvalid*(self: ComponentBase): bool {.inline.} =
  self.isAllInvalid or self.invalidationFlags != InvalidationNone

method invalidateComponent*(self: ComponentBase, flag: InvalidationFlag = InvalidationFlag.All, recursive: bool = false) =
  if not self.componentReady: return        # it will be added to the queue in ready()
  let isAlreadyInvalid = self.isComponentInvalid(flag)
  let isAlreadyDelayedInvalid = self.isValidating and self.delayedInvalidationFlags != {}

  if flag == InvalidationFlag.All:
    if self.isValidating: self.delayedInvalidationFlags.incl(InvalidationFlag.All)
    else: self.isAllInvalid = true
  else:
    if self.isValidating: self.delayedInvalidationFlags.incl(flag)
    elif flag notin self.invalidationFlags: self.invalidationFlags.incl(flag)

  if self.isValidating:
    if isAlreadyDelayedInvalid: return      # already queued
    inc self.invalidateCount
    if self.invalidateCount >= 10:
      raise newException(ValueError, "The validation queue returned too many times during validation (" &
        self.className & "#" & self.id & "). This may be an infinite loop.")
    validation_manager.instance().add(ComponentRoot(self))
    return
  elif isAlreadyInvalid:
    if recursive:
      for child in self.childComponents: child.invalidateComponent(flag, recursive)
    return

  self.invalidateCount = 0
  validation_manager.instance().add(ComponentRoot(self))
  if recursive:
    for child in self.childComponents: child.invalidateComponent(flag, recursive)

proc invalidateComponent*(self: ComponentBase, flagName: string) {.inline.} =
  case flagName.toLowerAscii()
  of "layout": self.invalidateComponent(InvalidationFlag.Layout)
  of "position": self.invalidateComponent(InvalidationFlag.Position)
  of "display": self.invalidateComponent(InvalidationFlag.Display)
  of "data": self.invalidateComponent(InvalidationFlag.Data)
  of "style": self.invalidateComponent(InvalidationFlag.Style)
  else: self.invalidateComponent(InvalidationFlag.Layout)

method invalidateComponentLayout*(self: ComponentBase, recursive: bool = false) =
  self.invalidateComponent(InvalidationFlag.Layout, recursive)

proc invalidateComponentPosition*(self: ComponentBase, recursive: bool = false) =
  self.invalidateComponent(InvalidationFlag.Position, recursive)

proc invalidateComponentDisplay*(self: ComponentBase, recursive: bool = false) =
  self.invalidateComponent(InvalidationFlag.Display, recursive)

method invalidateComponentData*(self: ComponentBase, recursive: bool = false) =
  self.invalidateComponent(InvalidationFlag.Data, recursive)

proc invalidateComponentStyle*(self: ComponentBase, force: bool = false, recursive: bool = false) =
  if force: self.style = nil
  self.invalidateComponent(InvalidationFlag.Style, recursive)

method initializeComponent*(self: ComponentBase) {.base.} = discard
method validateInitialSize*(self: ComponentBase, isInitialized: bool) {.base.} = discard
method validateComponentData*(self: ComponentBase) {.base.} = discard
method validateComponentStyle*(self: ComponentBase) {.base.} = discard
method validateComponentPosition*(self: ComponentBase) {.base.} = discard
method validateComponentLayout*(self: ComponentBase): bool {.base.} = false
method validateDisplayObjects*(self: ComponentBase, textDisplay, textInput, imageDisplay: bool) {.base.} = discard

proc validateComponentInternal(self: ComponentBase, nextFrame: bool = true) =
  let dataInvalid = self.isComponentInvalid(InvalidationFlag.Data)
  let styleInvalid = self.isComponentInvalid(InvalidationFlag.Style)
  let positionInvalid = self.isComponentInvalid(InvalidationFlag.Position)
  var displayInvalid = self.isComponentInvalid(InvalidationFlag.Display)
  let layoutInvalid = self.isComponentInvalid(InvalidationFlag.Layout) and not self.layoutLocked
  if dataInvalid: self.validateComponentData()
  if styleInvalid: self.validateComponentStyle()
  let tdInvalid = self.isComponentInvalid(InvalidationFlag.TextDisplay)
  let tiInvalid = self.isComponentInvalid(InvalidationFlag.TextInput)
  let idInvalid = self.isComponentInvalid(InvalidationFlag.ImageDisplay)
  if tdInvalid or tiInvalid or idInvalid: self.validateDisplayObjects(tdInvalid, tiInvalid, idInvalid)
  if positionInvalid: self.validateComponentPosition()
  if layoutInvalid:
    displayInvalid = self.validateComponentLayout() or displayInvalid
  if displayInvalid or styleInvalid:
    validation_manager.instance().addDisplay(ComponentRoot(self), nextFrame)

method validateComponent*(self: ComponentBase, nextFrame: bool = true) =
  if not self.componentReady or self.isDisposed or self.isValidating or not self.isComponentInvalid():
    return
  let wasInitialized = self.isInitialized
  if not wasInitialized:
    self.initializeComponent()
    self.isInitialized = true
  self.isValidating = true
  self.validateComponentInternal(nextFrame)
  self.validateInitialSize(wasInitialized)
  self.invalidationFlags = InvalidationNone
  self.isAllInvalid = false
  if InvalidationFlag.All in self.delayedInvalidationFlags:
    self.isAllInvalid = true
  self.invalidationFlags = self.delayedInvalidationFlags - {InvalidationFlag.All}
  self.delayedInvalidationFlags = InvalidationNone
  self.isValidating = false

proc syncComponentValidation*(self: ComponentBase, nextFrame: bool = true) =
  var count = 0
  while self.isComponentInvalid():
    # a component that is not ready (not attached yet) cannot validate: leave it invalid and let the
    # normal validation pass pick it up once it is attached (otherwise this loop could never settle)
    if not self.componentReady or self.isDisposed: return
    self.validateComponent(nextFrame)
    for child in self.childComponents:
      child.syncComponentValidation(nextFrame)
    inc count
    if count >= 10:
      raise newException(ValueError, "syncComponentValidation did not settle for " & self.id & " (" & self.className & ")")

proc validateNow*(self: ComponentBase) =
  for child in self.childComponents: child.validateNow()
  self.invalidateComponent()
  self.syncComponentValidation(false)

method updateComponentDisplay*(c: ComponentBase) = discard
method getNativeConfigProperties*(c: ComponentBase, query: string): Table[string, string] {.base.} =
  initTable[string, string]()

# (localX/localY for mouse events live here because they need Component geometry)
proc localX*(self: MouseEvent, scaleX: float = 1.0): float =
  if self.target.isNil: return 0.0
  ((self.screenX * scaleX) - self.target.screenLeft()) / scaleX

proc localY*(self: MouseEvent, scaleY: float = 1.0): float =
  if self.target.isNil: return 0.0
  ((self.screenY * scaleY) - self.target.screenTop()) / scaleY


when defined(js):
  proc objectId(c: ComponentBase): int =
    {.emit: "if (!`c`.__nimuiId) { window.__nimuiIdSeq = (window.__nimuiIdSeq || 0) + 1; `c`.__nimuiId = window.__nimuiIdSeq; } `result` = `c`.__nimuiId;".}
  proc hash*(c: Component): Hash = hash(objectId(c))
  proc hash*(c: ComponentBase): Hash = hash(objectId(c))
else:
  proc hash*(c: Component): Hash = hash(cast[pointer](c))
  proc hash*(c: ComponentBase): Hash = hash(cast[pointer](c))
