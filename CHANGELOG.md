# Changelog

All notable changes to `ViewCompose` will be documented in this file.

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
