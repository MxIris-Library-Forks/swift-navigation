#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit

extension NSSavePanel {
    /// Creates a save panel that writes the URL the user chooses to a binding.
    ///
    /// The binding is written when the panel, shown with
    /// ``ObjectiveC/NSObject/modal(isPresented:onDismiss:content:)`` or
    /// ``AppKit/NSWindow/sheet(isPresented:onDismiss:content:)``, ends with the user confirming
    /// their choice, before the presentation's `onDismiss` runs. Cancelling leaves the binding as it
    /// is. A panel the app runs itself, with `begin(completionHandler:)` or `runModal()`, does not
    /// write it: the app learns what the user chose from the panel's response instead.
    ///
    /// - Parameter url: A binding to write the chosen URL to.
    public convenience init(url: UIBinding<URL?>) {
        self.init()
        bind(url: url)
    }

    /// Creates a save panel that hands the URL the user chooses to a closure.
    ///
    /// ```swift
    /// window.sheet(isPresented: $model.isExporting) { [unowned self] in
    ///   let panel = NSSavePanel(onChooseURL: { [unowned self] url in model.export(to: url) })
    ///   panel.nameFieldStringValue = "Report.pdf"
    ///   return panel
    /// }
    /// ```
    ///
    /// The closure runs when a binding given to ``init(url:)`` would be written: once the user has
    /// confirmed their choice, before the presentation's `onDismiss`. It does not run when the user
    /// cancels, nor for a panel the app runs itself. An open panel created like this hands over the
    /// first of the chosen URLs.
    ///
    /// - Parameter onChooseURL: A closure that gets the chosen URL.
    public convenience init(onChooseURL: @escaping (_ url: URL) -> Void) {
        self.init()
        appKitNavigationConfirmedChoiceBindings.onChooseURL = onChooseURL
    }

    /// Writes the URL the user chooses in this panel to a binding.
    ///
    /// The binding is written as described in ``init(url:)``. Binding again replaces the binding
    /// given before.
    ///
    /// - Parameter binding: A binding to write the chosen URL to.
    /// - Returns: A token that stops writing to the binding once cancelled.
    @discardableResult
    public func bind(url binding: UIBinding<URL?>) -> ObserveToken {
        // NB: Cancels the previous binding's token, which the app may still hold. Its clean-up
        //     clears only the binding it stored, never the one stored below, whenever it runs.
        unbindURL()
        let confirmedChoiceBindings = appKitNavigationConfirmedChoiceBindings
        let bindingIdentifier = UUID()
        confirmedChoiceBindings.url = binding
        confirmedChoiceBindings.urlBindingIdentifier = bindingIdentifier
        let observationToken = ObserveToken { [weak confirmedChoiceBindings] in
            MainActor.runOnMainThread {
                guard
                    let confirmedChoiceBindings,
                    confirmedChoiceBindings.urlBindingIdentifier == bindingIdentifier
                else { return }
                confirmedChoiceBindings.url = nil
                confirmedChoiceBindings.urlBindingIdentifier = nil
            }
        }
        observationTokens[\NSSavePanel.url] = observationToken
        return observationToken
    }

    /// Stops writing the URL the user chooses to the binding given to ``bind(url:)``.
    public func unbindURL() {
        observationTokens[\NSSavePanel.url]?.cancel()
        observationTokens[\NSSavePanel.url] = nil
    }
}

extension NSOpenPanel {
    /// Creates an open panel that writes the URLs the user chooses to a binding.
    ///
    /// The binding is written when the panel, shown with
    /// ``ObjectiveC/NSObject/modal(isPresented:onDismiss:content:)`` or
    /// ``AppKit/NSWindow/sheet(isPresented:onDismiss:content:)``, ends with the user confirming
    /// their choice, before the presentation's `onDismiss` runs. Cancelling leaves the binding as it
    /// is. A panel the app runs itself, with `begin(completionHandler:)` or `runModal()`, does not
    /// write it: the app learns what the user chose from the panel's response instead.
    ///
    /// - Parameter urls: A binding to write the chosen URLs to.
    public convenience init(urls: UIBinding<[URL]>) {
        self.init()
        bind(urls: urls)
    }

    /// Creates an open panel that hands the URLs the user chooses to a closure.
    ///
    /// ```swift
    /// window.sheet(isPresented: $model.isImporting) { [unowned self] in
    ///   let panel = NSOpenPanel(onChooseURLs: { [unowned self] urls in model.importFiles(at: urls) })
    ///   panel.allowsMultipleSelection = true
    ///   return panel
    /// }
    /// ```
    ///
    /// The closure runs when a binding given to ``init(urls:)`` would be written: once the user has
    /// confirmed their choice, before the presentation's `onDismiss`. It does not run when the user
    /// cancels, nor for a panel the app runs itself.
    ///
    /// - Parameter onChooseURLs: A closure that gets the chosen URLs.
    public convenience init(onChooseURLs: @escaping (_ urls: [URL]) -> Void) {
        self.init()
        appKitNavigationConfirmedChoiceBindings.onChooseURLs = onChooseURLs
    }

    /// Writes the URLs the user chooses in this panel to a binding.
    ///
    /// The binding is written as described in ``init(urls:)``. Binding again replaces the binding
    /// given before.
    ///
    /// - Parameter binding: A binding to write the chosen URLs to.
    /// - Returns: A token that stops writing to the binding once cancelled.
    @discardableResult
    public func bind(urls binding: UIBinding<[URL]>) -> ObserveToken {
        // NB: See 'NSSavePanel.bind(url:)'.
        unbindURLs()
        let confirmedChoiceBindings = appKitNavigationConfirmedChoiceBindings
        let bindingIdentifier = UUID()
        confirmedChoiceBindings.urls = binding
        confirmedChoiceBindings.urlsBindingIdentifier = bindingIdentifier
        let observationToken = ObserveToken { [weak confirmedChoiceBindings] in
            MainActor.runOnMainThread {
                guard
                    let confirmedChoiceBindings,
                    confirmedChoiceBindings.urlsBindingIdentifier == bindingIdentifier
                else { return }
                confirmedChoiceBindings.urls = nil
                confirmedChoiceBindings.urlsBindingIdentifier = nil
            }
        }
        observationTokens[\NSOpenPanel.urls] = observationToken
        return observationToken
    }

    /// Stops writing the URLs the user chooses to the binding given to ``bind(urls:)``.
    public func unbindURLs() {
        observationTokens[\NSOpenPanel.urls]?.cancel()
        observationTokens[\NSOpenPanel.urls] = nil
    }
}

extension NSSavePanel {
    /// Writes what the user chose to the bindings given to ``bind(url:)`` and
    /// ``NSOpenPanel/bind(urls:)``, and hands it to the closures the panel was created with, once
    /// the panel has ended with the user confirming it.
    ///
    /// AppKit reports the choice only through the panel's response, which only whoever runs the
    /// panel sees: the library's sheet and modal presentation call this.
    func appKitNavigationWriteConfirmedChoice() {
        guard
            let confirmedChoiceBindings = objc_getAssociatedObject(self, confirmedChoiceBindingsKey)
                as? ConfirmedChoiceBindings
        else { return }
        confirmedChoiceBindings.url?.wrappedValue = url
        if let openPanel = self as? NSOpenPanel {
            confirmedChoiceBindings.urls?.wrappedValue = openPanel.urls
            confirmedChoiceBindings.onChooseURLs?(openPanel.urls)
        }
        if let url {
            confirmedChoiceBindings.onChooseURL?(url)
        }
    }

    /// The bindings this panel writes the user's choice to, made on first use.
    fileprivate var appKitNavigationConfirmedChoiceBindings: ConfirmedChoiceBindings {
        if let confirmedChoiceBindings = objc_getAssociatedObject(self, confirmedChoiceBindingsKey)
            as? ConfirmedChoiceBindings
        {
            return confirmedChoiceBindings
        }
        let confirmedChoiceBindings = ConfirmedChoiceBindings()
        objc_setAssociatedObject(
            self, confirmedChoiceBindingsKey, confirmedChoiceBindings,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        return confirmedChoiceBindings
    }
}

/// The bindings a save or open panel writes the user's choice to, and the closures that get it.
@MainActor
private final class ConfirmedChoiceBindings {
    var url: UIBinding<URL?>?
    var urls: UIBinding<[URL]>?
    // NB: A token cancelled off the main thread lets go of its binding only once the main thread
    //     gets to it, by which time the panel may have been bound again. These tell the binding
    //     stored now apart from the earlier ones, so that letting go of one leaves a later one.
    var urlBindingIdentifier: UUID?
    var urlsBindingIdentifier: UUID?
    var onChooseURL: ((URL) -> Void)?
    var onChooseURLs: (([URL]) -> Void)?
}

@MainActor
private let confirmedChoiceBindingsKey = malloc(1)!

#endif
