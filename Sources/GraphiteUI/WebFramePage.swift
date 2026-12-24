/**
 * File: WebFramePage.swift
 * ------------------------
 * Layer: UI
 * Description: The live page of a note's web frame: a web view of its own with Graphite's frame data store, no access
 *              to the vault or the app, new windows in the browser, how its loading went, and on the Mac the wheel past its
 *              end handed to the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import SwiftUI
import WebKit
import GraphiteCore

/// How a frame's page is loading.
enum WebFrameLoadState: Equatable {
    case loading
    case loaded
    /// The page could not be loaded, and why, in words for the person reading.
    case failed(String)
}

/// The web views of note frames (decision 5 of `Docs/Iframe-embeds-todo.md`). Each frame has a web view of its own, made
/// with nothing of the app's: no script message handler, no URL scheme handler, no user script and no file access, so a
/// page cannot reach the vault, Graphite or the community plugins' runtime (whose views have their own stores). Every
/// frame shares one website data store, Graphite's own, so a site keeps its cookies and settings as in a browser.
enum WebFrameWebViews {
    /// The frames' website data store's identifier, fixed so the store outlives a launch; never a plugin vault's.
    static let dataStoreIdentifier = UUID(uuid: (0x47, 0x52, 0x41, 0x50, 0x48, 0x49, 0x54, 0x45, 0x46, 0x52, 0x41, 0x4D, 0x45, 0x53, 0x00, 0x01))
    @MainActor static let dataStore = WKWebsiteDataStore(forIdentifier: dataStoreIdentifier)

    @MainActor static func configuration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        // No page of a note starts a sound by itself. A silent video may start, as in a browser: with `.all` WebKit loads
        // no video before the tap on it, then leaves its poster over the playing picture, or never loads it (HUNT-1226).
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        // A video's own full screen button works, as in a browser's frame: a page may ask only after a click in it.
        configuration.preferences.isElementFullscreenEnabled = true
        #if canImport(UIKit)
        // A video plays in its frame on the iPhone too, as in a browser's frame, rather than full screen.
        configuration.allowsInlineMediaPlayback = true
        #endif
        return configuration
    }

    @MainActor static func make() -> WKWebView {
        #if os(macOS)
        let webView: WKWebView = WebFrameWebView(frame: .zero, configuration: configuration())
        #else
        let webView = WKWebView(frame: .zero, configuration: configuration())
        #endif
        #if canImport(UIKit)
        // The frame sits in the note's column; the window's safe areas are the note's, not the page's.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
        return webView
    }

    /// The request that loads a frame's page: its address, with Graphite's identity as the HTTP `Referer`. A web view
    /// loading a page by itself sends none, and YouTube's player refuses to play without one (Error 153, "Video player
    /// configuration error"); YouTube asks an application that embeds it to send `https://` and its bundle identifier
    /// (YouTube API Services, Required Minimum Functionality). Only the application is named, never the note or the vault.
    static func request(for address: URL, bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> URLRequest {
        var request = URLRequest(url: address)
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            request.setValue("https://\(bundleIdentifier)/", forHTTPHeaderField: "Referer")
        }
        return request
    }

    /// Whether a page may go to `address` inside its frame. Only web pages: a vault file, a `file:` address or another
    /// app's scheme is refused, and a link to a web page that opens a new window goes to the browser instead
    /// (`WebFramePageController.webView(_:createWebViewWith:for:windowFeatures:)`).
    static func allowsNavigation(to address: URL?, isMainFrame: Bool) -> Bool {
        guard let scheme = address?.scheme?.lowercased() else { return false }
        if scheme == "http" || scheme == "https" { return true }
        // A page's own frames may hold a blank page, a script's document or one it made.
        return !isMainFrame && ["about", "blob", "data", "javascript"].contains(scheme)
    }

    /// WebKit's "frame load interrupted by policy change": a navigation the frame refused, or a download it does not start.
    static func isRefusedNavigation(_ error: any Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == "WebKitErrorDomain" && nsError.code == 102
    }

    /// What a failed load says, in words: offline, a site not found, or the system's own explanation.
    static func message(for error: any Error) -> String? {
        let nsError = error as NSError
        // A load replaced by another, or stopped because the frame left the screen, is not a failure.
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return nil }
        if isRefusedNavigation(error) { return nil }
        guard nsError.domain == NSURLErrorDomain else { return couldNotLoad }
        switch nsError.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed: return "You're offline."
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return "The site can't be found."
        case NSURLErrorCannotConnectToHost: return "The site isn't answering."
        case NSURLErrorTimedOut: return "The site took too long to answer."
        case NSURLErrorAppTransportSecurityRequiresSecureConnection: return "The page isn't on a secure (https) address."
        default: return couldNotLoad
        }
    }

    private static let couldNotLoad = "The page couldn't be loaded."
    /// The frame's own address is a file to download, or leads to another app.
    static let notAPage = "The address isn't a web page."
}

/// A frame's live page: its web view while it has one, how its loading went, and what the page may do. Kept by the
/// frame's view, so its state outlasts a web view given up off screen; the web view keeps it as its delegates.
@MainActor @Observable
final class WebFramePageController: NSObject {
    private(set) var loadState: WebFrameLoadState = .loading
    @ObservationIgnored private(set) weak var webView: WKWebView?
    @ObservationIgnored private var loadedAddress: URL?
    /// Whether anything of the address's page has arrived; a navigation refused after that leaves the page as it is.
    @ObservationIgnored private var hasPageArrived = false
    /// Counts the loads, so what an earlier one still had to say about its page is not taken for the one after it.
    @ObservationIgnored private var loadNumber = 0
    /// Opens a web page in the system browser, for a link the page opens in a new window.
    @ObservationIgnored var openExternally: (URL) -> Void = { _ in }
    @ObservationIgnored let questions = WebFramePageQuestions()

    /// Gives the controller a new web view, which loads `address`.
    func attach(_ webView: WKWebView, address: URL) {
        webView.navigationDelegate = self
        webView.uiDelegate = self
        self.webView = webView
        load(address)
    }

    /// Loads `address` when the web view shows another page's.
    func load(_ address: URL) {
        guard let webView, loadedAddress != address else { return }
        loadedAddress = address
        loadNumber += 1
        hasPageArrived = false
        questions.startAnew()
        setLoadState(.loading)
        webView.load(WebFrameWebViews.request(for: address))
    }

    /// Loads the page again after a failure.
    func reload() {
        guard let address = loadedAddress else { return }
        loadedAddress = nil
        load(address)
    }

    /// Lets the web view go: its page stops and its web process can end.
    func detach(_ webView: WKWebView) {
        questions.end()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        if self.webView === webView { self.webView = nil }
        loadedAddress = nil
    }

    /// Shows the page once its text is read. `didFinish` waits for every picture, advertisement and script of the page
    /// too, and one that never answers kept a page ready to be read behind the loading sign for a minute.
    private func showPageOnceItsTextIsRead(in webView: WKWebView) async {
        let number = loadNumber
        let script = "if (document.readyState === 'loading') "
            + "await new Promise(done => document.addEventListener('DOMContentLoaded', done, { once: true })); return true;"
        let isRead = try? await webView.callAsyncJavaScript(script, contentWorld: .defaultClient) as? Bool // The page went: its load says how.
        guard isRead == true, number == loadNumber, self.webView === webView, loadState == .loading else { return }
        setLoadState(.loaded)
    }

    private func setLoadState(_ state: WebFrameLoadState) {
        if loadState != state { loadState = state }
    }
}

extension WebFramePageController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        return WebFrameWebViews.allowsNavigation(to: navigationAction.request.url, isMainFrame: isMainFrame) ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
        // A link followed inside the frame shows its page once it has loaded; the frame keeps the page it shows meanwhile.
        if loadState != .loaded { setLoadState(.loading) }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation?) {
        hasPageArrived = true
        if loadState == .loading { Task { await showPageOnceItsTextIsRead(in: webView) } }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        setLoadState(.loaded)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) {
        if let message = WebFrameWebViews.message(for: error) {
            setLoadState(.failed(message))
        } else if WebFrameWebViews.isRefusedNavigation(error), !hasPageArrived {
            // Nothing else comes: the frame said it was loading for ever (HUNT-939).
            setLoadState(.failed(WebFrameWebViews.notAPage))
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) {
        if let message = WebFrameWebViews.message(for: error) { setLoadState(.failed(message)) }
    }

    /// The system ends a page's web process when memory runs low; the frame says so and offers to load it again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        questions.end()
        setLoadState(.failed("The page stopped."))
    }
}

extension WebFramePageController: WKUIDelegate {
    /// A link the page opens in a new window (`target="_blank"`, `window.open`) opens in the browser (decision 5).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let address = navigationAction.request.url, let scheme = address.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            openExternally(address)
        }
        return nil
    }

    // Without these a page's `alert()` said nothing, and its `confirm()` and `prompt()` were answered with Cancel.

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await questions.ask(.message, message: message, site: Self.site(of: frame.securityOrigin), over: webView.window)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await questions.ask(.confirmation, message: message, site: Self.site(of: frame.securityOrigin), over: webView.window).isAccepted
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        let site = Self.site(of: frame.securityOrigin)
        return await questions.ask(.text(suggestion: defaultText ?? ""), message: prompt, site: site, over: webView.window).text
    }

    #if os(macOS)
    /// A page's upload button. On the iPad and the iPhone WebKit shows the system's document picker by itself.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let request = WebFrameFileRequest(site: Self.site(of: frame.securityOrigin), allowsSeveral: parameters.allowsMultipleSelection,
                                          allowsFolders: parameters.allowsDirectories)
        return await questions.files(for: request, over: webView.window)
    }
    #endif

    /// The site of a frame of the page, with its port when it is an unusual one.
    private static func site(of origin: WKSecurityOrigin) -> String? {
        guard !origin.host.isEmpty else { return nil }
        return origin.port == 0 ? origin.host : "\(origin.host):\(origin.port)"
    }
}

/// Holds a frame's web view while it is in a window. A Live Preview block's view taken off screen into the pool of kept
/// views, or any view that leaves its window, gives its web view up at once, and makes a new one when it is back: the
/// web view and its web process are not kept for a page nobody sees. SwiftUI does not update a view out of a window, so
/// this is decided here, as the window changes, rather than in the frame's SwiftUI state.
final class WebFramePageContainer: WebFramePageContainerBase {
    let controller: WebFramePageController
    var address: URL {
        didSet { if address != oldValue { controller.load(address) } }
    }
    private(set) var webView: WKWebView?

    init(controller: WebFramePageController, address: URL) {
        self.controller = controller
        self.address = address
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("A frame's page is made in code.") }

    #if canImport(UIKit)
    override func didMoveToWindow() {
        super.didMoveToWindow()
        windowDidChange()
    }
    #else
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowDidChange()
    }
    #endif

    private func windowDidChange() {
        if window == nil {
            releaseWebView()
        } else if webView == nil {
            let webView = WebFrameWebViews.make()
            webView.frame = bounds
            #if canImport(UIKit)
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            #else
            webView.autoresizingMask = [.width, .height]
            #endif
            addSubview(webView)
            self.webView = webView
            controller.attach(webView, address: address)
        }
    }

    func releaseWebView() {
        guard let webView else { return }
        controller.detach(webView)
        webView.removeFromSuperview()
        self.webView = nil
    }
}

#if canImport(UIKit)
typealias WebFramePageContainerBase = UIView
#else
typealias WebFramePageContainerBase = NSView
#endif

/// The web view of a frame's page, sized by its frame (`WebFramePageContainer`).
struct WebFramePage {
    let address: URL
    let controller: WebFramePageController
    let openExternally: (URL) -> Void

    func makeCoordinator() -> WebFramePageController { controller }

    @MainActor private func makeContainer() -> WebFramePageContainer {
        controller.openExternally = openExternally
        return WebFramePageContainer(controller: controller, address: address)
    }
}

#if canImport(UIKit)
extension WebFramePage: UIViewRepresentable {
    func makeUIView(context: Context) -> WebFramePageContainer { makeContainer() }

    func updateUIView(_ container: WebFramePageContainer, context: Context) {
        container.address = address
    }

    static func dismantleUIView(_ container: WebFramePageContainer, coordinator: WebFramePageController) {
        container.releaseWebView()
    }
}
#else
extension WebFramePage: NSViewRepresentable {
    func makeNSView(context: Context) -> WebFramePageContainer { makeContainer() }

    func updateNSView(_ container: WebFramePageContainer, context: Context) {
        container.address = address
    }

    static func dismantleNSView(_ container: WebFramePageContainer, coordinator: WebFramePageController) {
        container.releaseWebView()
    }
}
#endif

#if os(macOS)

/// A frame's web view on the Mac. In Obsidian the note scrolls on once a frame's page reaches its end; a web view
/// otherwise keeps every wheel step over it, so a page as tall as the window stopped the note (found 2026-11-12). The
/// page's scroll position is read after each step, in a world of Graphite's own (`WKContentWorld.defaultClient`) that
/// the page's scripts cannot see, and the next step past an end goes to the scroll view around the frame.
final class WebFrameWebView: WKWebView {
    private(set) var scrollEdges = WebFramePageScrollEdges()
    private var readsScrollEdges = false

    override func scrollWheel(with event: NSEvent) {
        if scrollEdges.passesToNote(deltaY: Double(event.scrollingDeltaY)), let noteScrollView = superview?.enclosingScrollView {
            noteScrollView.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
        readScrollEdges()
    }

    /// Reads where the page is scrolled; one read at a time, as wheel steps come faster than answers.
    func readScrollEdges() {
        guard !readsScrollEdges else { return }
        readsScrollEdges = true
        Task { @MainActor [weak self] in
            defer { self?.readsScrollEdges = false }
            let script = "const element = document.scrollingElement || document.documentElement; "
                + "return [element.scrollTop, window.innerHeight, element.scrollHeight];"
            guard let self,
                  let numbers = try? await self.callAsyncJavaScript(script, contentWorld: .defaultClient) as? [Double], // No answer: edges kept.
                  numbers.count == 3 else { return }
            self.scrollEdges = WebFramePageScrollEdges(scrollTop: numbers[0], viewportHeight: numbers[1], scrollHeight: numbers[2])
        }
    }
}
#endif
