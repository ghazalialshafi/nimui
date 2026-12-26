## Interactive scrollable container supporting inertial touch panning, mouse-wheel scrolling,
## virtual viewport clipping, and dynamic scrollbar auto-hiding.

import std/[options, math, times]
import ../constants/mouse_button
import ../constants/scroll_mode
import ../constants/scroll_policy
import ../actions/action_type
import ../core/component
export component
import ../core/interactive_component
import ../core/composite_builder
import ../core/screen
import ../events/events
import ../containers/box
import ../components/label
import ../components/scroll
import ../components/range
import ../components/horizontal_scroll
import ../components/vertical_scroll
import ../geom/point
import ../geom/rectangle
import ../geom/size as geomSize
import ../layouts/layout as layoutMod
import ../layouts/layout_factory
import ../layouts/scroll_view_layout
import ../layouts/vertical_virtual_layout
import ../styles/style
import ../call_later
import ../util/timer
import ../util/variant
import ../events/ui_event
import ../events/mouse_event
import ../events/scroll_event
import ../events/drag_event
import ../events/action_event
import ../behaviours/behaviour
import ../behaviours/data_behaviour
import ../behaviours/default_behaviour
export interactive_component

const InertialTimeConstant = 325.0

type
  InertiaState = object
    screenPos: Point
    targetPos: Point
    amplitude: Point
    direction: Point
    timestamp: float

  ScrollView* = ref object of InteractiveComponent
    virtualVal*: bool
    contentLayoutNameVal*: string
    contentWidthVal*, contentHeightVal*: Option[float]
    percentContentWidthVal*, percentContentHeightVal*: Option[float]
    scrollMouseButtonVal*: MouseButton
    scrollModeVal*: ScrollMode
    horizontalScrollPolicyVal*: ScrollPolicy
    verticalScrollPolicyVal*: ScrollPolicy
    autoHideScrollsVal*: bool
    allowAutoScrollVal*: bool
    emptyContentsComponentVal*: Component
    emptyContentsTextVal*: string
    scrollPolicyVal*: ScrollPolicy
    hscrollThumbSizeVal*, vscrollThumbSizeVal*: Option[float]
    actionOverride*: proc(e: ActionEvent) {.closure.}   ## Haxe subclasses override ScrollViewEvents.onActionStart (ListView/TableView)
    actionHScrollStep*: float
    disallowHybrid*: bool          ## TableView: isHybridScroller = false
    svEvents*: ScrollViewEvents

  ScrollViewBuilder* = ref object of CompositeBuilder
    contents*: Box
    contentsLayoutName*: string
    verticalConstraint*: proc(): float {.closure.}   ## e.g. TableView header height

  ScrollViewEvents* = ref object of Events
    scrollView: ScrollView
    offset: Point
    lastMousePos: Point
    inertia: InertiaState
    containerEventsPaused: bool
    fadeTimer: Timer
    # listeners are stored so hasEvent/unregisterEvent work (Haxe: method references)
    leftDownL, middleDownL, rightDownL, moveL, upL, wheelL: proc(e: MouseEvent) {.closure.}
    actionL: proc(e: ActionEvent) {.closure.}
    hChangeL, vChangeL, shownL, contentsResizeL, compAddedL, compRemovedL: proc(e: UIEvent) {.closure.}
    hScrollL, vScrollL: proc(e: ScrollEvent) {.closure.}
    inertialL: proc() {.closure.}
    resumeL: proc() {.closure.}

proc newScrollView*(): ScrollView

# Builders and Content Sizing
# --- forward declarations (auto) ---
proc createContentContainer*(self: ScrollViewBuilder, layoutName: string)
proc onContentsChanged(self: ScrollViewBuilder, e: UIEvent)
method create*(self: ScrollViewBuilder)
method addComponent*(self: ScrollViewBuilder, child: Component): Component
method removeComponent*(self: ScrollViewBuilder, child: Component, dispose: bool = true, invalidate: bool = true): Component
method register*(self: ScrollViewEvents)
proc ensureVisible*(self: ScrollView, c: Component)
proc hscrollPos*(self: ScrollView): float
proc `hscrollPos=`*(self: ScrollView, val: float)
proc vscrollPos*(self: ScrollView): float
proc `vscrollPos=`*(self: ScrollView, val: float)
proc newScrollViewBuilder*(sv: ScrollView): ScrollViewBuilder =
  ScrollViewBuilder(component: sv, contents: nil, contentsLayoutName: "vertical")

proc checkScrolls*(self: ScrollViewBuilder)
proc updateScrollRect*(self: ScrollViewBuilder)

proc createContentContainer*(self: ScrollViewBuilder, layoutName: string) =
  if self.contents.isNil:
    self.contents = newBox()
    let b = self
    self.contents.registerEvent(EventComponentAdded, proc(e: UIEvent) = b.onContentsChanged(e))
    self.contents.registerEvent(EventComponentRemoved, proc(e: UIEvent) = b.onContentsChanged(e))
    self.contents.addClass("scrollview-contents")
    self.contents.id = "scrollview-contents"
    self.contents.layout = createFromName(layoutName)
    discard self.component.addComponent(self.contents)
    self.contentsLayoutName = layoutName
    let sv = ScrollView(self.component)
    if sv.percentContentWidthVal.isSome: self.contents.percentWidth = sv.percentContentWidthVal.get()
    elif sv.contentWidthVal.isSome: self.contents.width = sv.contentWidthVal.get()
    if sv.percentContentHeightVal.isSome: self.contents.percentHeight = sv.percentContentHeightVal.get()
    elif sv.contentHeightVal.isSome: self.contents.height = sv.contentHeightVal.get()

method create*(self: ScrollViewBuilder) =
  let sv = ScrollView(self.component)
  self.createContentContainer(sv.contentLayoutNameVal)

proc isEmptyContentsMarker(child: Component): bool =
  child.id == "emptyContentsComponent" or child.hasClass("empty-contents-component")

proc isScrollChrome(child: Component): bool =
  child of HorizontalScroll or child of VerticalScroll or child.hasClass("scrollview-contents")

proc checkEmptyContentsComponent*(self: ScrollViewBuilder, contentsComponent: Component = nil) =
  ## Haxe ScrollViewBuilder.checkEmptyContentsComponent
  if self.contents.isNil: return
  let sv = ScrollView(self.component)
  let empty = sv.emptyContentsComponentVal
  if empty.isNil: return
  let target = if contentsComponent.isNil: Component(self.contents) else: contentsComponent
  let contains = sv.childComponents.find(empty) != -1
  if target.numComponents == 0:
    if not contains:
      empty.addClass("empty-contents-component")
      discard sv.addComponent(empty)
    if sv.emptyContentsTextVal.len > 0:
      if empty of Label:
        empty.text = sv.emptyContentsTextVal
      else:
        let lbl = findComponent[Label](empty, "", recursive = true)
        if not lbl.isNil: lbl.text = sv.emptyContentsTextVal
    empty.show()
  elif contains:
    empty.hide()

proc onContentsChanged(self: ScrollViewBuilder, e: UIEvent) =
  self.checkEmptyContentsComponent(e.target)

method numComponents*(self: ScrollViewBuilder): Option[int] =
  if self.contents.isNil: none(int) else: some(self.contents.numComponents)

method addComponent*(self: ScrollViewBuilder, child: Component): Component =
  let sv = ScrollView(self.component)
  if sv.emptyContentsComponentVal.isNil and isEmptyContentsMarker(child):
    sv.emptyContentsComponentVal = child
    self.checkEmptyContentsComponent()
    return child
  elif not sv.emptyContentsComponentVal.isNil and isEmptyContentsMarker(child) and
       child != sv.emptyContentsComponentVal:
    discard sv.removeComponent(sv.emptyContentsComponentVal)
    sv.emptyContentsComponentVal = child
    self.checkEmptyContentsComponent()
    return child
  if not sv.emptyContentsComponentVal.isNil and child == sv.emptyContentsComponentVal:
    return nil
  if isScrollChrome(child) or self.contents.isNil: return nil
  var contentsComponent: Component = nil
  if child of Box:
    let b = self
    child.registerEvent(EventComponentAdded, proc(e: UIEvent) = b.onContentsChanged(e))
    child.registerEvent(EventComponentRemoved, proc(e: UIEvent) = b.onContentsChanged(e))
    contentsComponent = child
  let res = self.contents.addComponent(child)
  self.checkEmptyContentsComponent(contentsComponent)
  self.checkScrolls()
  res

method addComponentAt*(self: ScrollViewBuilder, child: Component, index: int): Component =
  if isScrollChrome(child) or self.contents.isNil: return nil
  let res = self.contents.addComponentAt(child, index)
  self.checkEmptyContentsComponent()
  self.checkScrolls()
  res

method removeComponent*(self: ScrollViewBuilder, child: Component, dispose: bool = true, invalidate: bool = true): Component =
  let sv = ScrollView(self.component)
  if not sv.emptyContentsComponentVal.isNil and child == sv.emptyContentsComponentVal:
    return nil
  if self.contents.isNil or isScrollChrome(child): return nil
  if child != self.contents and self.contents.childComponents.find(child) != -1:
    let res = self.contents.removeComponent(child, dispose, invalidate)
    self.checkEmptyContentsComponent()
    self.checkScrolls()
    return res
  nil

method removeComponentAt*(self: ScrollViewBuilder, index: int, dispose: bool = true, invalidate: bool = true): Component =
  if self.contents.isNil: return nil
  let res = self.contents.removeComponentAt(index, dispose, invalidate)
  self.checkEmptyContentsComponent()
  self.checkScrolls()
  res

method removeAllComponents*(self: ScrollViewBuilder, dispose: bool = true): bool =
  if self.contents.isNil: return false
  self.contents.removeAllComponents(dispose)
  self.checkEmptyContentsComponent()
  self.checkScrolls()
  true

method getComponentIndex*(self: ScrollViewBuilder, child: Component): int =
  if self.contents.isNil: -1 else: self.contents.getComponentIndex(child)

method setComponentIndex*(self: ScrollViewBuilder, child: Component, index: int): Component =
  if self.contents.isNil or isScrollChrome(child): return nil
  self.contents.setComponentIndex(child, index)
  child

method getComponentAt*(self: ScrollViewBuilder, index: int): Component =
  if self.contents.isNil: nil else: self.contents.getComponentAt(index)

method validateComponentLayout*(self: ScrollViewBuilder): bool =
  ## after the layout has sized the contents: refresh scrollbars + clip rect
  let before = if self.contents.isNil or self.contents.componentClipRect.isNil: ""
               else: $self.contents.componentClipRect.width & "x" & $self.contents.componentClipRect.height
  self.checkScrolls()
  let after = if self.contents.isNil or self.contents.componentClipRect.isNil: ""
              else: $self.contents.componentClipRect.width & "x" & $self.contents.componentClipRect.height
  before != after

proc registerInternal*(sv: ScrollView)   # forward (ScrollViewEvents section)

proc scrollContentHeight(self: ScrollViewBuilder): float =
  ## virtual views: contents only hold the rendered rows, so use the layout's full virtual height
  let sv = ScrollView(self.component)
  if sv.virtualVal and not sv.layout.isNil and sv.layout of VerticalVirtualLayout:
    return VerticalVirtualLayout(sv.layout).totalContentHeight()
  self.contents.height()

proc constraintModifier(self: ScrollViewBuilder): float =
  if self.verticalConstraint.isNil: 0.0 else: self.verticalConstraint()

proc createHScroll*(self: ScrollViewBuilder): HorizontalScroll =
  let sv = ScrollView(self.component)
  var hscroll = findComponent[HorizontalScroll](sv, "", recursive = false)
  let uSize = sv.layout.usableSize()
  if uSize.width <= 0: return hscroll
  let vcw = self.contents.width()
  if (vcw > uSize.width and hscroll.isNil) or sv.horizontalScrollPolicyVal == ScrollPolicy.Always:
    if hscroll.isNil:
      hscroll = newHorizontalScroll()
      hscroll.includeInLayout = not sv.autoHideScrollsVal
      hscroll.hidden = sv.autoHideScrollsVal
      hscroll.percentWidth = 100.0
      hscroll.allowFocus = false
      hscroll.id = "scrollview-hscroll"
      if sv.hscrollThumbSizeVal.isSome: hscroll.thumbSize = sv.hscrollThumbSizeVal
      discard sv.addComponent(hscroll)
      registerInternal(sv)
  if not hscroll.isNil:
    if sv.horizontalScrollPolicyVal == ScrollPolicy.Never:
      hscroll.includeInLayout = false
      hscroll.hidden = true
    elif sv.horizontalScrollPolicyVal == ScrollPolicy.Always:
      hscroll.includeInLayout = true
      hscroll.hidden = false
  hscroll

proc createVScroll*(self: ScrollViewBuilder): VerticalScroll =
  let sv = ScrollView(self.component)
  var vscroll = findComponent[VerticalScroll](sv, "", recursive = false)
  let uSize = sv.layout.usableSize()
  if uSize.height <= 0: return vscroll
  let vch = self.scrollContentHeight() + self.constraintModifier()
  if (vch > uSize.height and vscroll.isNil) or sv.verticalScrollPolicyVal == ScrollPolicy.Always:
    if vscroll.isNil:
      vscroll = newVerticalScroll()
      vscroll.includeInLayout = not sv.autoHideScrollsVal
      vscroll.hidden = sv.autoHideScrollsVal
      vscroll.percentHeight = 100.0
      vscroll.allowFocus = false
      vscroll.id = "scrollview-vscroll"
      if sv.vscrollThumbSizeVal.isSome: vscroll.thumbSize = sv.vscrollThumbSizeVal
      discard sv.addComponent(vscroll)
      registerInternal(sv)
  if not vscroll.isNil:
    if sv.verticalScrollPolicyVal == ScrollPolicy.Never:
      vscroll.includeInLayout = false
      vscroll.hidden = true
    elif sv.verticalScrollPolicyVal == ScrollPolicy.Always:
      vscroll.includeInLayout = true
      vscroll.hidden = false
  vscroll

proc destroyHScroll*(self: ScrollViewBuilder) =
  let h = findComponent[HorizontalScroll](self.component, "", recursive = false)
  if not h.isNil: discard self.component.removeComponent(h)

proc destroyVScroll*(self: ScrollViewBuilder) =
  let v = findComponent[VerticalScroll](self.component, "", recursive = false)
  if not v.isNil: discard self.component.removeComponent(v)

proc checkScrolls*(self: ScrollViewBuilder) =
  ## Haxe ScrollViewBuilder.checkScrolls: scrollbars are created/destroyed (not hidden),
  ## ScrollPolicy NEVER/ALWAYS respected. (Deviation: also runs for virtual views, because
  ## the Nim virtual layouts only update the scrollbar and do not create it.)
  let sv = ScrollView(self.component)
  if self.contents.isNil or sv.layout.isNil: return
  let uSize = sv.layout.usableSize()

  if uSize.width > 0:
    var hscroll = findComponent[HorizontalScroll](sv, "", recursive = false)
    let vcw = self.contents.width()
    if vcw > uSize.width:
      if hscroll.isNil: hscroll = self.createHScroll()
      if not hscroll.isNil:
        hscroll.max = vcw - uSize.width
        if sv.hscrollThumbSizeVal.isNone:
          hscroll.pageSize = (uSize.width / vcw) * hscroll.max
        hscroll.syncComponentValidation()
    elif sv.horizontalScrollPolicyVal == ScrollPolicy.Always:
      if hscroll.isNil: hscroll = self.createHScroll()
      if not hscroll.isNil:
        hscroll.max = 0.0
        hscroll.pageSize = 0.0
    elif not hscroll.isNil:
      self.destroyHScroll()

  if uSize.height > 0:
    var vscroll = findComponent[VerticalScroll](sv, "", recursive = false)
    let vch = self.scrollContentHeight() + self.constraintModifier()
    if vch > uSize.height:
      if vscroll.isNil: vscroll = self.createVScroll()
      if not vscroll.isNil:
        vscroll.max = vch - uSize.height
        if sv.vscrollThumbSizeVal.isNone:
          vscroll.pageSize = (uSize.height / vch) * vscroll.max
        vscroll.syncComponentValidation()
    elif sv.verticalScrollPolicyVal == ScrollPolicy.Always:
      if vscroll.isNil: vscroll = self.createVScroll()
      if not vscroll.isNil:
        vscroll.max = 0.0
        vscroll.pageSize = 0.0
    elif not vscroll.isNil:
      self.destroyVScroll()

  self.updateScrollRect()

proc updateScrollRect*(self: ScrollViewBuilder) =
  if self.contents.isNil or self.component.layout.isNil: return
  let sv = ScrollView(self.component)
  let uSize = self.component.layout.usableSize()
  let hscroll = findComponent[HorizontalScroll](self.component, "", recursive = false)
  let vscroll = findComponent[VerticalScroll](self.component, "", recursive = false)

  let xpos = if not hscroll.isNil: hscroll.pos else: 0.0
  let ypos = if sv.virtualVal and sv.layout of VerticalVirtualLayout: 0.0   # a virtual list positions its rows itself
             elif not vscroll.isNil: vscroll.pos
             else: 0.0

  let clipW = min(self.contents.width(), uSize.width)
  let inset = if self.verticalConstraint.isNil: 0.0 else: self.verticalConstraint()
  let clipH = min(self.contents.height(), uSize.height - inset)

  self.contents.componentClipRect = newRectangle(xpos, ypos, clipW, clipH)

# Events Management
proc isHybridScroller*(sv: ScrollView): bool {.inline.} =
  sv.scrollModeVal == ScrollMode.Hybrid and not sv.disallowHybrid

proc findH(sv: ScrollView): HorizontalScroll {.inline.} = findComponent[HorizontalScroll](sv, "", recursive = false)
proc findV(sv: ScrollView): VerticalScroll {.inline.} = findComponent[VerticalScroll](sv, "", recursive = false)

proc setInteractivityDisabled(c: Component, disable: bool) =
  ## Haxe ComponentBase.disableInteractivity (counter based, recursive)
  if disable: inc c.interactivityDisabledCounter else: dec c.interactivityDisabledCounter
  c.interactivityDisabled = c.interactivityDisabledCounter > 0
  for ch in c.childComponents: setInteractivityDisabled(ch, disable)

proc onContainerEventsStatusChanged(self: ScrollViewEvents) =
  let sv = self.scrollView
  let contents = findComponent[Component](sv, "scrollview-contents", recursive = false)
  if not contents.isNil:
    setInteractivityDisabled(contents, self.containerEventsPaused)
    if self.containerEventsPaused:
      contents.removeClass(":hover", true, true)
    else:
      let scr = screen.instance()
      if scr.currentMouseX.isSome and scr.currentMouseY.isSome:
        for c in contents.findComponentsUnderPoint(scr.currentMouseX.get(), scr.currentMouseY.get()):
          c.dispatch(newMouseEvent(EventMouseOver))
  let hscroll = findH(sv)
  let vscroll = findV(sv)
  if (not hscroll.isNil or not vscroll.isNil) and sv.autoHideScrollsVal:
    if self.containerEventsPaused:
      if not hscroll.isNil: hscroll.fadeIn()
      if not vscroll.isNil: vscroll.fadeIn()
    else:
      if not hscroll.isNil: hscroll.fadeOut()
      if not vscroll.isNil: vscroll.fadeOut()

proc pauseContainerEvents(self: ScrollViewEvents) =
  if self.containerEventsPaused: return
  self.containerEventsPaused = true
  self.onContainerEventsStatusChanged()

proc resumeContainerEvents(self: ScrollViewEvents) =
  if not self.containerEventsPaused: return
  self.containerEventsPaused = false
  self.onContainerEventsStatusChanged()

proc inertialScroll(self: ScrollViewEvents) =
  let sv = self.scrollView
  let elapsed = (epochTime() - self.inertia.timestamp) * 1000.0
  var finishedX = false
  if self.inertia.amplitude.x != 0.0:
    let deltaX = -self.inertia.amplitude.x * exp(-elapsed / InertialTimeConstant)
    if deltaX > 0.5 or deltaX < -0.5:
      let oldPos = sv.hscrollPos
      var newPos = if self.inertia.direction.x == 0.0: self.inertia.targetPos.x - deltaX
                   else: self.inertia.targetPos.x + deltaX
      let hmax = (let h = findH(sv); if h.isNil: 0.0 else: h.max)
      if newPos < 0.0: newPos = 0.0
      elif newPos > hmax: newPos = hmax
      sv.hscrollPos = newPos
      finishedX = (newPos == oldPos or newPos == 0.0 or newPos == hmax)
    else: finishedX = true
  else: finishedX = true
  var finishedY = false
  if self.inertia.amplitude.y != 0.0:
    let deltaY = -self.inertia.amplitude.y * exp(-elapsed / InertialTimeConstant)
    if deltaY > 0.5 or deltaY < -0.5:
      let oldPos = sv.vscrollPos
      var newPos = if self.inertia.direction.y == 0.0: self.inertia.targetPos.y - deltaY
                   else: self.inertia.targetPos.y + deltaY
      let vmax = (let v = findV(sv); if v.isNil: 0.0 else: v.max)
      if newPos < 0.0: newPos = 0.0
      elif newPos > vmax: newPos = vmax
      sv.vscrollPos = newPos
      finishedY = (newPos == oldPos or newPos == 0.0 or newPos == vmax)
    else: finishedY = true
  else: finishedY = true
  if finishedX and finishedY:
    sv.dispatch(newScrollEvent(EventScrollStop))
    callLater(self.resumeL)
  else:
    callLater(self.inertialL)

proc onMouseUp(self: ScrollViewEvents, e: MouseEvent) =
  let sv = self.scrollView
  let scr = screen.instance()
  scr.unregisterEvent(EventMouseMove, self.moveL)
  scr.unregisterEvent(EventMiddleMouseUp, self.upL)
  scr.unregisterEvent(EventRightMouseUp, self.upL)
  scr.unregisterEvent(EventMouseUp, self.upL)
  if sv.scrollModeVal == ScrollMode.Inertial:
    let elapsed = (epochTime() - self.inertia.timestamp) * 1000.0
    let deltaX = abs(self.inertia.screenPos.x - e.screenX)
    let deltaY = abs(self.inertia.screenPos.y - e.screenY)
    self.inertia.direction.x = if self.inertia.screenPos.x - e.screenX < 0.0: 0.0 else: 1.0
    var velocityX = deltaX / elapsed
    velocityX = 0.8 * (1000.0 * deltaX / (1.0 + elapsed)) + 0.2 * velocityX
    self.inertia.direction.y = if self.inertia.screenPos.y - e.screenY < 0.0: 0.0 else: 1.0
    var velocityY = deltaY / elapsed
    velocityY = 0.8 * (1000.0 * deltaY / (1.0 + elapsed)) + 0.2 * velocityY
    if velocityX <= 75.0 and velocityY <= 75.0:
      sv.dispatch(newScrollEvent(EventScrollStop))
      callLater(self.resumeL)
      return
    self.inertia.timestamp = epochTime()
    if not findH(sv).isNil: self.inertia.amplitude.x = 0.8 * velocityX
    if self.inertia.direction.x == 0.0:
      self.inertia.targetPos.x = round(sv.hscrollPos - self.inertia.amplitude.x)
    else:
      self.inertia.targetPos.x = round(sv.hscrollPos + self.inertia.amplitude.x)
    if not findV(sv).isNil: self.inertia.amplitude.y = 0.8 * velocityY
    if self.inertia.direction.y == 0.0:
      self.inertia.targetPos.y = round(sv.vscrollPos - self.inertia.amplitude.y)
    else:
      self.inertia.targetPos.y = round(sv.vscrollPos + self.inertia.amplitude.y)
    if sv.hscrollPos == self.inertia.targetPos.x and sv.vscrollPos == self.inertia.targetPos.y:
      sv.dispatch(newScrollEvent(EventScrollStop))
      callLater(self.resumeL)
      return
    if sv.hscrollPos == self.inertia.targetPos.x: self.inertia.amplitude.x = 0.0
    if sv.vscrollPos == self.inertia.targetPos.y: self.inertia.amplitude.y = 0.0
    callLater(self.inertialL)
  else:
    sv.removeClass(":down")
    sv.dispatch(newScrollEvent(EventScrollStop))
    callLater(self.resumeL)

proc onMouseMove(self: ScrollViewEvents, e: MouseEvent) =
  e.canceled = true
  let sv = self.scrollView
  let hscroll = findH(sv)
  if not hscroll.isNil:
    hscroll.pos = self.offset.x - e.screenX
    if abs(e.screenX - self.lastMousePos.x) > 0.0: self.pauseContainerEvents()   # haxeui_kha: > 0
  let vscroll = findV(sv)
  if not vscroll.isNil:
    vscroll.pos = self.offset.y - e.screenY
    if abs(e.screenY - self.lastMousePos.y) > 0.0: self.pauseContainerEvents()
  self.lastMousePos = newPoint(e.screenX, e.screenY)

proc onMouseDown(self: ScrollViewEvents, e: MouseEvent) =
  let sv = self.scrollView
  let hscroll = findH(sv)
  let vscroll = findV(sv)
  if hscroll.isNil and vscroll.isNil: return
  sv.addClass(":down")
  self.lastMousePos = newPoint(e.screenX, e.screenY)
  for c in sv.findComponentsUnderPoint(e.screenX, e.screenY):
    # Deviation from Haxe: a slider's track/knob (Range) also keeps its own drag, like text fields and scroll bars do. Without
    # this a slider inside a scrolling view could not be dragged (the scroll view cancels the screen mouse-move events and
    # pauses the contents), only tapped: on touch screens that is the normal case.
    if c.hasTextInput() or c of Scroll or c of Range: return
    if not c.claimsDrag.isNil and c.claimsDrag(e.screenX, e.screenY): return      # e.g. a table column edge / header drag
  self.offset = newPoint()
  if not hscroll.isNil: self.offset.x = hscroll.pos + e.screenX
  if not vscroll.isNil: self.offset.y = vscroll.pos + e.screenY
  if sv.scrollModeVal == ScrollMode.Inertial:
    self.inertia.targetPos.x = sv.hscrollPos
    self.inertia.targetPos.y = sv.vscrollPos
    self.inertia.amplitude.x = 0.0
    self.inertia.amplitude.y = 0.0
    self.inertia.screenPos.x = e.screenX
    self.inertia.screenPos.y = e.screenY
    self.inertia.timestamp = epochTime()
  let scr = screen.instance()
  if not scr.hasEvent(EventMouseMove, self.moveL): scr.registerEvent(EventMouseMove, self.moveL)
  if not scr.hasEvent(EventMiddleMouseUp, self.upL): scr.registerEvent(EventMiddleMouseUp, self.upL)
  if not scr.hasEvent(EventRightMouseUp, self.upL): scr.registerEvent(EventRightMouseUp, self.upL)
  if not scr.hasEvent(EventMouseUp, self.upL): scr.registerEvent(EventMouseUp, self.upL)

proc fadeScroll(self: ScrollViewEvents, scroll: Scroll) =
  if self.fadeTimer != nil:
    self.fadeTimer.stop(); self.fadeTimer = nil
  self.fadeTimer = newTimer(300, proc() =
    if not scroll.isNil: scroll.fadeOut()
    if self.fadeTimer != nil:
      self.fadeTimer.stop(); self.fadeTimer = nil)

proc onMouseWheel(self: ScrollViewEvents, e: MouseEvent) =
  let sv = self.scrollView
  if sv.scrollPolicyVal == ScrollPolicy.Never: return
  var primary: Scroll = findV(sv)
  var secondary: Scroll = findH(sv)
  if e.shiftKey: swap(primary, secondary)
  var scroll = primary
  if scroll.isNil: scroll = secondary
  if sv.isHybridScroller:
    if sv.autoHideScrollsVal and self.fadeTimer.isNil and not scroll.isNil: scroll.fadeIn()
    if sv.autoHideScrollsVal: self.fadeScroll(scroll)
    return
  if scroll.isNil: return
  let policy = if scroll.id == "scrollview-vscroll": sv.verticalScrollPolicyVal
               else: sv.horizontalScrollPolicyVal
  if policy == ScrollPolicy.Never: return
  if sv.autoHideScrollsVal and self.fadeTimer.isNil: scroll.fadeIn()
  e.canceled = true
  let amount = 50.0    # Haxe: TODO calculate this
  if e.delta > 0: scroll.pos = scroll.pos - amount
  elif e.delta < 0: scroll.pos = scroll.pos + amount
  if sv.autoHideScrollsVal: self.fadeScroll(scroll)

proc onActionStart(self: ScrollViewEvents, e: ActionEvent) =
  let sv = self.scrollView
  if not sv.actionOverride.isNil:
    sv.actionOverride(e)
    return
  if sv.scrollPolicyVal == ScrollPolicy.Never: return
  case e.action
  of ActionType.Down:
    if sv.verticalScrollPolicyVal != ScrollPolicy.Never:
      sv.vscrollPos = sv.vscrollPos + 1.0; e.repeater = true
  of ActionType.Up:
    if sv.verticalScrollPolicyVal != ScrollPolicy.Never:
      sv.vscrollPos = sv.vscrollPos - 1.0; e.repeater = true
  of ActionType.Left:
    if sv.horizontalScrollPolicyVal != ScrollPolicy.Never:
      sv.hscrollPos = sv.hscrollPos - 1.0; e.repeater = true
  of ActionType.Right:
    if sv.horizontalScrollPolicyVal != ScrollPolicy.Never:
      sv.hscrollPos = sv.hscrollPos + 1.0; e.repeater = true
  else: discard

proc newScrollViewEvents*(sv: ScrollView): ScrollViewEvents =
  let ev = ScrollViewEvents(
    target: sv, scrollView: sv, offset: newPoint(), lastMousePos: newPoint(),
    inertia: InertiaState(screenPos: newPoint(), targetPos: newPoint(), amplitude: newPoint(),
                          direction: newPoint(), timestamp: 0.0))
  ev.leftDownL = proc(e: MouseEvent) = (if sv.scrollMouseButtonVal == MouseButton.Left: ev.onMouseDown(e))
  ev.middleDownL = proc(e: MouseEvent) = (if sv.scrollMouseButtonVal == MouseButton.Middle: ev.onMouseDown(e))
  ev.rightDownL = proc(e: MouseEvent) = (if sv.scrollMouseButtonVal == MouseButton.Right: ev.onMouseDown(e))
  ev.moveL = proc(e: MouseEvent) = ev.onMouseMove(e)
  ev.upL = proc(e: MouseEvent) = ev.onMouseUp(e)
  ev.wheelL = proc(e: MouseEvent) = ev.onMouseWheel(e)
  ev.actionL = proc(e: ActionEvent) = ev.onActionStart(e)
  ev.inertialL = proc() = ev.inertialScroll()
  ev.resumeL = proc() = ev.resumeContainerEvents()
  ev.hChangeL = proc(e: UIEvent) =
    sv.invalidateComponentLayout()
    if not sv.compositeBuilder.isNil: ScrollViewBuilder(sv.compositeBuilder).updateScrollRect()
    sv.dispatch(newScrollEvent(EventScrollChange))
  ev.vChangeL = ev.hChangeL
  ev.hScrollL = proc(e: ScrollEvent) = sv.dispatch(newScrollEvent(EventScroll))
  ev.vScrollL = ev.hScrollL
  ev.shownL = proc(e: UIEvent) =
    sv.invalidateComponentLayout()
    let h = findH(sv); if not h.isNil: h.invalidateComponentLayout()
    let v = findV(sv); if not v.isNil: v.invalidateComponentLayout()
  ev.contentsResizeL = proc(e: UIEvent) =
    sv.invalidateComponentLayout()
  ev.compAddedL = proc(e: UIEvent) =
    if e.relatedComponent of Scroll:
      e.canceled = true
      sv.dispatch(newScrollEvent(EventScrollChange))
  ev.compRemovedL = ev.compAddedL
  ev

method register*(self: ScrollViewEvents) =
  ## Haxe ScrollViewEvents.register (idempotent: guarded with hasEvent)
  let sv = self.scrollView
  let contents = findComponent[Component](sv, "scrollview-contents", recursive = false)
  if not contents.isNil and not contents.hasEvent(EventResize, self.contentsResizeL):
    contents.registerEvent(EventResize, self.contentsResizeL)
  let hscroll = findH(sv)
  if not hscroll.isNil:
    if not hscroll.hasEvent(EventChange, self.hChangeL): hscroll.registerEvent(EventChange, self.hChangeL)
    if not hscroll.hasEvent(EventScroll, self.hScrollL): hscroll.registerEvent(EventScroll, self.hScrollL)
  let vscroll = findV(sv)
  if not vscroll.isNil:
    if not vscroll.hasEvent(EventChange, self.vChangeL): vscroll.registerEvent(EventChange, self.vChangeL)
    if not vscroll.hasEvent(EventScroll, self.vScrollL): vscroll.registerEvent(EventScroll, self.vScrollL)
  if sv.scrollModeVal in {ScrollMode.Default, ScrollMode.Drag, ScrollMode.Inertial} or sv.isHybridScroller:
    if not sv.hasEvent(EventMouseDown, self.leftDownL):
      sv.registerEvent(EventMiddleMouseDown, self.middleDownL)
      sv.registerEvent(EventMouseDown, self.leftDownL)
      sv.registerEvent(EventRightMouseDown, self.rightDownL)
  elif sv.hasEvent(EventMouseDown, self.leftDownL):
    sv.unregisterEvent(EventMiddleMouseDown, self.middleDownL)
    sv.unregisterEvent(EventMouseDown, self.leftDownL)
    sv.unregisterEvent(EventRightMouseDown, self.rightDownL)
  if not sv.hasEvent(EventShown, self.shownL): sv.registerEvent(EventShown, self.shownL)
  if not sv.hasEvent(EventComponentAdded, self.compAddedL): sv.registerEvent(EventComponentAdded, self.compAddedL)
  if not sv.hasEvent(EventComponentRemoved, self.compRemovedL): sv.registerEvent(EventComponentRemoved, self.compRemovedL)
  if not sv.hasEvent(EventMouseWheel, self.wheelL): sv.registerEvent(EventMouseWheel, self.wheelL, -100)
  if not sv.hasEvent(EventActionStart, self.actionL): sv.registerEvent(EventActionStart, self.actionL, -100)

proc registerInternal*(sv: ScrollView) =
  if not sv.svEvents.isNil: sv.svEvents.register()

proc setupScrollView*(self: ScrollView, builderFactory: proc(c: Component): CompositeBuilder {.closure.} = nil,
                      typeNames: varargs[string]) =
  ## shared ScrollView construction used by subclasses (TreeView, ListView, TableView ...)
  self.virtualVal = false
  self.contentLayoutNameVal = "vertical"
  self.contentWidthVal = none(float)
  self.contentHeightVal = none(float)
  self.percentContentWidthVal = none(float)
  self.percentContentHeightVal = none(float)
  self.scrollMouseButtonVal = MouseButton.Left
  self.scrollModeVal = ScrollMode.Default
  self.horizontalScrollPolicyVal = ScrollPolicy.Auto
  self.verticalScrollPolicyVal = ScrollPolicy.Auto
  self.allowAutoScrollVal = true
  self.scrollPolicyVal = ScrollPolicy.Auto
  self.layoutFactory = proc(): Layout =
    let l = newScrollViewLayout()
    l.isHybrid = proc(): bool = self.isHybridScroller
    l.autoHideScrolls = self.autoHideScrollsVal
    l
  if builderFactory.isNil:
    self.compositeBuilderFactory = proc(c: Component): CompositeBuilder = newScrollViewBuilder(ScrollView(c))
  else:
    self.compositeBuilderFactory = builderFactory
  self.initInteractiveComponent()
  if typeNames.len == 0: self.addTypeClasses("ScrollView", "InteractiveComponent")
  else: self.addTypeClasses(typeNames)
  self.svEvents = newScrollViewEvents(self)
  self.svEvents.register()

proc newScrollView*(): ScrollView =
  result = ScrollView()
  result.setupScrollView()

proc calcOffset(self: ScrollView, c: Component, which: string): float =
  var r = c.parentComponent
  while not r.isNil:
    if not r.style.isNil:
      case which
      of "left": result += r.style.paddingLeft.get(0.0)
      of "right": result += r.style.paddingRight.get(0.0)
      of "top": result += r.style.paddingTop.get(0.0)
      of "bottom": result += r.style.paddingBottom.get(0.0)
      else: discard
    r = r.parentComponent
    if r == Component(self): break

proc ensureVisible*(self: ScrollView, c: Component) =
  ## faithful port of Haxe EnsureVisible behaviour
  if not self.allowAutoScrollVal or c.isNil or c == Component(self): return
  if not self.isReady:
    self.registerEvent(EventReady, proc(e: UIEvent) = self.ensureVisible(c))
    return
  let hscroll = findComponent[HorizontalScroll](self, "", recursive = false)
  let vscroll = findComponent[VerticalScroll](self, "", recursive = false)
  let hscrollPos = if hscroll.isNil: 0.0 else: hscroll.pos
  let vscrollPos = if vscroll.isNil: 0.0 else: vscroll.pos
  let cRect = newRectangle(c.screenLeft(), c.screenTop(), c.width(), c.height())
  let compRect = newRectangle(c.screenLeft() + hscrollPos, c.screenTop() + vscrollPos, c.width(), c.height())
  let scrollRect = newRectangle(self.screenLeft(), self.screenTop(), self.width(), self.height())
  let usable = self.layout.usableSize()
  let fixedRect = newRectangle(scrollRect.left, scrollRect.top, usable.width, usable.height)
  if fixedRect.containsRect(cRect): return
  var newH = hscrollPos
  var newV = vscrollPos
  let fixedRight = compRect.right - scrollRect.left
  let fixedLeft = compRect.left - scrollRect.left
  let fixedBottom = compRect.bottom - scrollRect.top
  let fixedTop = compRect.top - scrollRect.top
  if not fixedRect.containsPoint(cRect.right, cRect.top):
    newH = fixedRight - usable.width + (self.calcOffset(c, "right") - 1.0)
  elif not fixedRect.containsPoint(cRect.left, cRect.top):
    newH = fixedLeft - (self.calcOffset(c, "left") + 1.0)
  if not fixedRect.containsPoint(cRect.left, cRect.bottom):
    newV = fixedBottom - usable.height + (self.calcOffset(c, "bottom") - 1.0)
  elif not fixedRect.containsPoint(cRect.left, cRect.top):
    newV = fixedTop - (self.calcOffset(c, "top") + 1.0)
  if not hscroll.isNil: hscroll.pos = newH
  if not vscroll.isNil: vscroll.pos = newV

proc hscrollPos*(self: ScrollView): float =
  let hscroll = findComponent[HorizontalScroll](self, "", recursive = false)
  if not hscroll.isNil: hscroll.pos else: 0.0

proc `hscrollPos=`*(self: ScrollView, val: float) =
  let hscroll = findComponent[HorizontalScroll](self, "", recursive = false)
  if not hscroll.isNil:
    hscroll.pos = val
    if not self.compositeBuilder.isNil:
      ScrollViewBuilder(self.compositeBuilder).updateScrollRect()

proc vscrollPos*(self: ScrollView): float =
  let vscroll = findComponent[VerticalScroll](self, "", recursive = false)
  if not vscroll.isNil: vscroll.pos else: 0.0

proc `vscrollPos=`*(self: ScrollView, val: float) =
  let vscroll = findComponent[VerticalScroll](self, "", recursive = false)
  if not vscroll.isNil:
    vscroll.pos = val
    if not self.compositeBuilder.isNil:
      ScrollViewBuilder(self.compositeBuilder).updateScrollRect()


# ---- contentWidth / percentContentWidth / contentHeight / percentContentHeight (Haxe behaviours of the same names)
proc scrollContents(self: ScrollView): Component =
  findComponent[Component](self, "scrollview-contents", recursive = false)

proc `contentWidth=`*(self: ScrollView, value: float) =
  self.contentWidthVal = some(value); self.percentContentWidthVal = none(float)
  let c = self.scrollContents()
  if not c.isNil:
    c.percentWidth = none(float)
    c.width = value
proc `percentContentWidth=`*(self: ScrollView, value: float) =
  self.percentContentWidthVal = some(value); self.contentWidthVal = none(float)
  let c = self.scrollContents()
  if not c.isNil:
    c.clearWidth()
    c.percentWidth = value
proc `contentHeight=`*(self: ScrollView, value: float) =
  self.contentHeightVal = some(value); self.percentContentHeightVal = none(float)
  let c = self.scrollContents()
  if not c.isNil:
    c.percentHeight = none(float)
    c.height = value
proc `percentContentHeight=`*(self: ScrollView, value: float) =
  self.percentContentHeightVal = some(value); self.contentHeightVal = none(float)
  let c = self.scrollContents()
  if not c.isNil:
    c.clearHeight()
    c.percentHeight = value
proc contentWidth*(self: ScrollView): float =
  let c = self.scrollContents(); if c.isNil: 0.0 else: c.width()
proc contentHeight*(self: ScrollView): float =
  let c = self.scrollContents(); if c.isNil: 0.0 else: c.height()


# ---- plain properties (Haxe @:behaviour fields). NOTE: backing fields are named *Val so these procs are not shadowed.
proc scrollMode*(self: ScrollView): ScrollMode = self.scrollModeVal
proc `scrollMode=`*(self: ScrollView, v: ScrollMode) =
  self.scrollModeVal = v
  self.registerInternal()          # Haxe ScrollModeBehaviour.validateData -> registerInternalEvents(true)
proc scrollMouseButton*(self: ScrollView): MouseButton = self.scrollMouseButtonVal
proc `scrollMouseButton=`*(self: ScrollView, v: MouseButton) = self.scrollMouseButtonVal = v
proc scrollPolicy*(self: ScrollView): ScrollPolicy = self.scrollPolicyVal
proc `scrollPolicy=`*(self: ScrollView, v: ScrollPolicy) =
  self.scrollPolicyVal = v
  self.horizontalScrollPolicyVal = v
  self.verticalScrollPolicyVal = v
  self.invalidateComponentLayout()
proc horizontalScrollPolicy*(self: ScrollView): ScrollPolicy = self.horizontalScrollPolicyVal
proc `horizontalScrollPolicy=`*(self: ScrollView, v: ScrollPolicy) =
  self.horizontalScrollPolicyVal = v; self.invalidateComponentLayout()
proc verticalScrollPolicy*(self: ScrollView): ScrollPolicy = self.verticalScrollPolicyVal
proc `verticalScrollPolicy=`*(self: ScrollView, v: ScrollPolicy) =
  self.verticalScrollPolicyVal = v; self.invalidateComponentLayout()
proc emptyContentsComponent*(self: ScrollView): Component = self.emptyContentsComponentVal
proc `emptyContentsComponent=`*(self: ScrollView, c: Component) =
  self.emptyContentsComponentVal = c
  if self.compositeBuilder of ScrollViewBuilder:
    ScrollViewBuilder(self.compositeBuilder).checkEmptyContentsComponent()

proc emptyContentsText*(self: ScrollView): string = self.emptyContentsTextVal
proc `emptyContentsText=`*(self: ScrollView, value: string) =
  ## Haxe EmptyContentsText behaviour
  self.emptyContentsTextVal = value
  var empty = self.emptyContentsComponentVal
  if empty.isNil:
    var found = findComponent[Component](self, "empty-contents-component", recursive = false)
    if found.isNil:
      let lbl = newLabel()
      lbl.addClass("empty-contents-component")
      lbl.text = value
      self.emptyContentsComponent = lbl
  elif empty of Label:
    empty.text = value
  else:
    let lbl = findComponent[Label](empty, "", recursive = true)
    if not lbl.isNil: lbl.text = value

proc autoHideScrolls*(self: ScrollView): bool = self.autoHideScrollsVal
proc `autoHideScrolls=`*(self: ScrollView, v: bool) =
  self.autoHideScrollsVal = v
  if self.layout of ScrollViewLayout: ScrollViewLayout(self.layout).autoHideScrolls = v
  self.invalidateComponentLayout()
proc allowAutoScroll*(self: ScrollView): bool = self.allowAutoScrollVal
proc `allowAutoScroll=`*(self: ScrollView, v: bool) = self.allowAutoScrollVal = v

proc hscrollMax*(self: ScrollView): float =
  let h = findComponent[HorizontalScroll](self, "", recursive = false); (if h.isNil: 0.0 else: h.max)
proc vscrollMax*(self: ScrollView): float =
  let v = findComponent[VerticalScroll](self, "", recursive = false); (if v.isNil: 0.0 else: v.max)
proc hscrollPageSize*(self: ScrollView): float =
  let h = findComponent[HorizontalScroll](self, "", recursive = false); (if h.isNil: 0.0 else: h.pageSize)
proc vscrollPageSize*(self: ScrollView): float =
  let v = findComponent[VerticalScroll](self, "", recursive = false); (if v.isNil: 0.0 else: v.pageSize)
proc `hscrollThumbSize=`*(self: ScrollView, val: float) =
  self.hscrollThumbSizeVal = some(val)
  let h = findComponent[HorizontalScroll](self, "", recursive = false)
  if not h.isNil: h.thumbSize = some(val)
proc `vscrollThumbSize=`*(self: ScrollView, val: float) =
  self.vscrollThumbSizeVal = some(val)
  let v = findComponent[VerticalScroll](self, "", recursive = false)
  if not v.isNil: v.thumbSize = some(val)
proc `thumbSize=`*(self: ScrollView, val: float) =
  self.`hscrollThumbSize=`(val); self.`vscrollThumbSize=`(val)
proc isScrollableHorizontally*(self: ScrollView): bool =
  let h = findComponent[HorizontalScroll](self, "", recursive = false); not h.isNil and h.max > 0.0
proc isScrollableVertically*(self: ScrollView): bool =
  let v = findComponent[VerticalScroll](self, "", recursive = false); not v.isNil and v.max > 0.0
proc isScrollable*(self: ScrollView): bool =
  self.isScrollableHorizontally() or self.isScrollableVertically()
