# Changelog

All notable changes to `ViewCompose` will be documented in this file.

## [0.2.0] - 2026-12-21

### Performance & Benchmarks
- **Subtree Memoization (`SubtreeMemoCache`, `MemoizedView`, `MemoizedLayout`)**: Thread-safe $O(1)$ LRU subtree cache keyed by `(ViewID, Type + Key, SizeConstraints, LayoutEnvironment)` with `.memoized(by:)` and automatic `.memoized()` for `Hashable & Sendable` views/layouts, skipping both `body` evaluation and subtree layout on hits (23.5× faster on 20-card single-item updates in benchmarks).
- **Automated Benchmark Suite (`ViewComposeBenchmark`)**: Added executable Release benchmark target comparing pure geometry, cold/warm CoreText cards, subtree memoization, Auto Layout `NSStackView` layout & view counts, 10,000-item `LazyList` viewport slicing, and 100-card `Incremental Mount` scrolling.

### Zero-Boilerplate UIKit / AppKit Adoption & Layout Containers
- **`ComposeLayoutView` (UIKit & AppKit)**: Zero-boilerplate base class for existing native views—override `layoutBody` to get automatic `addSubview`, `layoutSubviews` / `layout`, conditional view hiding, and `sizeThatFits` / `intrinsicContentSize`.
- **Enhanced `UIView` / `NSView` Adapters**: `applyLayout` now supports `autoAddSubviews` (default `true`), added `measureLayout(in:_:)`, and expanded fluent native modifiers (`.frame`, `.aspectRatio`, `.padding(horizontal:vertical:)`, `.layoutPriority`, `.gridSpan`, `.overlay`).
- **`GridLayout` & `.overlay(...)`**: Added 2D grid container with column spanning (`GridSpanKey` / `.gridSpan(_:)`) and row-stretch alignment, plus foreground `.overlay(alignment:_:)` (`OverlayView` / `OverlayLayout`) that preserves base measurement size.

### RichText & Host Interaction Enhancements
- **Clickable Truncation Tail (`truncationSpans` / `.truncationToken` / `.expandToken`)**: `RichText` supports styled, clickable truncation tails (e.g., `"… 展开全文"`) integrated directly into the host hit-test table with zero extra views.
- **Host-Level Long Press (`.onLongPress` & `RichText.onLinkLongPress`)**: Unified long-press detection on `LayoutMountView` with automatic tap suppression on trigger, drag-out cancellation, and zero-overhead merging when chaining `.onTap(...).onLongPress(...)`.
- **Animated Layout Transitions**: `LayoutMountView.render(..., animated:animationDuration:)` smoothly animates both native views and pure `CALayer` nodes (`position` & `bounds` transitions).

## [0.1.0] - 2026-12-21

### Core Architecture
- **`LayoutCore`**: Minimal 3-declaration layout kernel (`SizeConstraints`, `LayoutResult`, `protocol Layout`) with zero UIKit/AppKit dependencies and strict Swift 6 concurrency compliance.
- **Extensible Layout Primitives**:
  - Open `LayoutDataKey`, `AlignmentLine` (`.firstBaseline`), `@TaskLocal` `LayoutEnvironment`, `IntrinsicSizeProviding`, and `_PayloadGroup` multi-payload aggregation.
  - Standard & advanced containers: `HStack`, `VStack`, `ZStack`, `FlowLayout`, `WaterfallLayout`, `Padding` (including `horizontal`/`vertical` and per-edge overloads), `Sized`, `Frame`, `AspectRatio`, `FixedSize`, `FlexibleSize`, `Weight`, `LayoutPriority`, and `Spacer`.

### Declarative View, Typography & Mounting
- **CoreText Typography & Native `RichText`**:
  - Thread-safe `TextLayout` / `Text` with `FontWeight`, `FontDesign`, `TextAlignment`, `minimumLineHeight`, `letterSpacing`, `TextTruncationMode` (`.tail`/`.middle`/`.head`/`.clip`), custom `truncationToken`, `underline`, `strikethrough`, `accessibilityLabel`, fluent value-type modifiers, and $O(1)$ LRU `TextLayoutCache`.
  - Native `RichTextLayout` / `RichText` with `@TextSpanBuilder`, inline attachments (`badge`, `icon`, `image`, `attachment` via `CTRunDelegate`), wrapped multi-line link hit-testing coexisting with outer `.onTap`, grouped `CAShapeLayer` press highlight with fade-out animation, optional press text color inversion (`highlightedTextColor`), and `RichTextLayoutCache`.
- **Built-in UI Primitives**:
  - `ColorView`, `Divider` (1px displayScale-aligned pure `CALayer`), `Image` (SF Symbols, named assets, `ComposeCGImage`, `cornerRadius` + dynamic `border`, fluent modifiers), `Button` (`.plain`/`.tinted`/`.filled`/`.bordered`), `.background(...)`, `.onTap(...)`, `PlatformView`, and `HostedView`.
  - `ComposeColor` with encapsulated storage, Hex/RGBA, `.opacity(_:)`, Dark Mode dynamic colors, and semantic system colors.
- **Flat Mounting & Host Hit-Testing (`MountEngine`)**:
  - Pure `CALayer` mounting for decorative backgrounds and dividers with unified Z-Order interleaving.
  - Single-layer host `CAShapeLayer` hit-testing & press highlight with zero persistent tap views, `MountSpec.stateKey` update skipping, `onRecycle` lifecycle cleanup, `visibleRect` incremental mount, and shared `ViewReusePool`.

### Runtime & Platform Hosts
- **List & Reactive Runtime**: `HeightIndex` (Order-Statistic B-Tree), `ScrollAnchorResolver`, `LazyList`, `AsyncLayoutScheduler`, `LayoutResultCache`, and `Observation`-based `ReactiveLayoutDriver` with sync first frame and RunLoop `.beforeCommit` coalescing.
- **Platform Integration**: `ComposeHostingController` (iOS & macOS), `ComposeTableView` (iOS, with `applyItems` diffing, budgeted background preheating, and `scrollViewDelegate` forwarding), `UIKitAdapter` (`ViewLeaf`, `UIView.applyLayout`, `Bound`), and `AppKitAdapter` (`NSViewLeaf`, `NSView.applyLayout`).
- **Demos & Tests**: iOS Demo app (including Showcase Feed, Storefront, RichText, Reactive, Advanced, and Native UIView scenes), macOS interactive/smoke demo, GitHub Actions CI, and 60 unit tests.
