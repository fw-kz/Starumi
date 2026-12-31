import XCTest

final class LabTests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "app.starumi.player")
    var n = 0

    private func shot(_ name: String) {
        n += 1
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = String(format: "%02d-%@", n, name)
        a.lifetime = .keepAlways
        add(a)
    }
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        if onPad {
            let f = app.windows.firstMatch.frame
            return onScreen(f.minX + x * f.width, f.minY + y * f.height)
        }
        return app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
    /// There the app is in a window, and what counts from its corner misses.
    private let onPad = UIDevice.current.userInterfaceIdiom == .pad
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private func onScreen(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        home.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }
    private func drag(_ a: CGFloat, _ b: CGFloat) {
        at(0.5, a).press(forDuration: 0.05, thenDragTo: at(0.5, b))
    }
    private func sdrag(_ a: CGFloat, _ b: CGFloat) {
        at(0.03, a).press(forDuration: 0.05, thenDragTo: at(0.03, b))
    }
    /// Taps by position, so an element that goes away in between is only a
    /// missed tap, not the end of the test.
    @discardableResult
    private func tap(_ label: String, wait: Double = 6, exact: Bool = false, last: Bool = false) -> Bool {
        let all = app.descendants(matching: .any)
            .matching(NSPredicate(format: exact ? "label == %@" : "label BEGINSWITH %@", label))
        guard all.firstMatch.waitForExistence(timeout: wait) else {
            shot("missing-\(label)")
            return false
        }
        let e = last ? all.element(boundBy: max(0, all.count - 1)) : all.firstMatch
        guard let f = try? e.snapshot().frame else {
            shot("gone-\(label)")
            return false
        }
        if n < 2100 { print("NOTE tap \(label) at \(f), window \(app.windows.firstMatch.frame), app \(app.frame)") }
        if onPad { onScreen(app.windows.firstMatch.frame.minX + f.midX, f.midY).tap(); return true }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
        return true
    }

    private func tree(_ name: String) {
        let t = XCTAttachment(string: app.debugDescription)
        t.name = name; t.lifetime = .keepAlways; add(t)
    }

    private func settings() { at(0.62, 0.944).tap(); sleep(2) }
    private func open() {
        continueAfterFailure = true
        app.launch(); sleep(7)
        if tap("Agree and continue", wait: 3) { sleep(9) }
    }

    private func bar(_ x: CGFloat) { at(x, 0.944).tap(); sleep(2) }

    /// A tab by its name. Before 0.8.2 the bar has none that a test can see, so
    /// there it goes by its place.
    private func bar(_ label: String, at x: CGFloat) {
        if named(label).waitForExistence(timeout: 12) { tap(label, wait: 1, exact: true, last: true) } else { at(x, 0.944).tap() }
        sleep(2)
    }

    /// The big button of a show's page, whatever it says by now.
    private func play() {
        for word in ["Resume", "Play"] where starts(word) { tap(word, wait: 2); return }
        shot("nothing-to-play")
    }

    /// Into a show and back, from the big card and from a poster, and the
    /// bar on the way down and up.
    func test1Moves() {
        open(); shot("discover")
        at(0.5, 0.35).tap(); sleep(3); shot("show"); tree("tree-show")
        at(0.005, 0.5).press(forDuration: 0.05, thenDragTo: at(0.9, 0.52)); sleep(2); shot("swiped-back")
        at(0.5, 0.35).tap(); sleep(3)
        at(0.09, 0.09).tap(); sleep(2); shot("button-back")
        drag(0.75, 0.35); sleep(2); shot("split")
        drag(0.4, 0.5); sleep(1); shot("whole")
        drag(0.75, 0.35); sleep(1); shot("split-again")
        at(0.5, 0.4).press(forDuration: 0.05, thenDragTo: at(0.5, 0.7), withVelocity: 1800, thenHoldForDuration: 0)
        sleep(1); shot("whole-again")
        drag(0.75, 0.35); sleep(1); at(0.12, 0.944).tap(); sleep(1); shot("tapped-circle")
        drag(0.75, 0.35); sleep(2); shot("posters")
        at(0.2, 0.66).tap(); sleep(3); shot("poster-show")
        at(0.09, 0.09).tap(); sleep(2); shot("poster-back")
        at(0.6, 0.66).tap(); sleep(3)
        at(0.005, 0.5).press(forDuration: 0.05, thenDragTo: at(0.7, 0.55)); sleep(2); shot("poster-swiped")
    }

    func test2Library() {
        n = 20; open()
        bar(0.38); shot("library-empty")
        bar(0.13)
        tap("Library: Not in library"); sleep(1); shot("plus-menu")
        tap("Watching", wait: 3, exact: true, last: true); sleep(2)
        at(0.8, 0.35).press(forDuration: 0.05, thenDragTo: at(0.2, 0.35)); sleep(2)
        tap("Library: Not in library"); sleep(1)
        tap("Plan to watch", wait: 3, exact: true, last: true); sleep(2); shot("added")
        bar(0.38); shot("library-grid"); tree("tree-library")
        tap("Watching,"); sleep(1); shot("library-watching")
        tap("Library options"); sleep(1); shot("library-menu")
        tap("Grid", wait: 3, exact: true, last: true); sleep(2); shot("library-as-grid")
        tap("Manage"); sleep(1); shot("grid-row-menu")
        at(0.5, 0.75).tap(); sleep(1); shot("menu-closed")
        tap("Library options"); sleep(1)
        tap("List", wait: 3, exact: true, last: true); sleep(2); shot("library-list")
        tap("Manage"); sleep(1); shot("row-menu")
        tap("Watched", wait: 3, exact: true, last: true); sleep(2); shot("moved")
        bar(0.13); bar(0.38); shot("kept")
        tap("All,"); sleep(1)
        tap("Library options"); sleep(1)
        tap("Title", wait: 3, exact: true, last: true); sleep(1); shot("by-title")
        tap("Search library"); sleep(2); shot("library-search")
        app.typeText("zzz"); sleep(1); shot("library-none")
        tap("Close search"); sleep(1); shot("library-closed")
    }

    func test3Settings() {
        n = 50; open(); settings(); shot("settings")
        drag(0.7, 0.3); sleep(1); shot("settings-end")
        tap("All settings"); sleep(2); shot("all-settings")
        tap("Interface"); sleep(2); shot("interface"); tree("tree-interface")
        at(0.09, 0.09).tap(); sleep(1); at(0.09, 0.09).tap(); sleep(2); shot("settings-back")
        tap("Playback"); sleep(2); tap("Upscaling", wait: 3); sleep(2); shot("upscaling")
        at(0.09, 0.12).tap(); sleep(2); shot("back-to-playback")
        at(0.005, 0.5).press(forDuration: 0.05, thenDragTo: at(0.7, 0.52)); sleep(2); shot("back-to-settings")
    }

    func test4Search() {
        n = 70; open()
        at(0.879, 0.944).tap(); sleep(2); shot("search")
        tap("Search titles"); sleep(2)
        app.typeText("frieren\n"); sleep(6); shot("search-results"); tree("tree-search")
        at(0.5, 0.35).tap(); sleep(3); shot("result-show")
        at(0.09, 0.09).tap(); sleep(2); shot("result-back")
    }

    /// The last look before a version goes out.
    func test5Last() {
        open(); shot("discover")
        at(0.5, 0.35).tap(); sleep(3); shot("show")
        at(0.005, 0.5).press(forDuration: 0.05, thenDragTo: at(0.35, 0.51), withVelocity: 160, thenHoldForDuration: 1)
        sleep(2); shot("after-slow-swipe")
        at(0.09, 0.09).tap(); sleep(2); shot("back")
        tap("Library: Not in library"); sleep(1)
        tap("Watching", wait: 3, exact: true, last: true); sleep(2)
        bar(0.38); shot("library")
        tap("Manage"); sleep(1); shot("row-menu")
        at(0.2, 0.7).tap(); sleep(1); shot("menu-closed")
        settings(); drag(0.7, 0.3); sleep(1)
        tap("All settings"); sleep(2); shot("all-settings")
        tap("Interface"); sleep(2); shot("interface")
        at(0.005, 0.5).press(forDuration: 0.05, thenDragTo: at(0.7, 0.52)); sleep(2); shot("all-settings-again")
        drag(0.35, 0.7); sleep(1); shot("bar-whole")
        at(0.09, 0.09).tap(); sleep(2); shot("settings")
    }

    /// 0.8: Search, and going back by pulling down.
    func test6Search() {
        n = 100; open(); shot("discover")
        at(0.879, 0.944).tap(); sleep(5); shot("search"); tree("tree-search")
        drag(0.8, 0.3); sleep(2); shot("search-genres")
        at(0.3, 0.5).tap(); sleep(4); shot("genre")
        at(0.09, 0.09).tap(); sleep(2)
        drag(0.3, 0.8); sleep(2); shot("search-top")
        tap("Shows and films"); sleep(2); shot("keyboard")
        app.typeText("frieren"); sleep(5); shot("typed"); tree("tree-typed")
        app.typeText("\n"); sleep(2); shot("results")
        tap("Sort by"); sleep(1); shot("sort")
        tap("Rating", wait: 3, exact: true, last: true); sleep(4); shot("by-rating")
        tap("Filters"); sleep(2); shot("filters")
        tap("Fantasy", last: true); sleep(1)
        tap("Season", last: true); sleep(1); shot("season")
        tap("Back", last: true); sleep(1)
        tap("Close", last: true); sleep(5); shot("filtered")
        at(0.2, 0.5).tap(); sleep(5); shot("title")
        at(0.5, 0.3).press(forDuration: 0.05, thenDragTo: at(0.54, 0.41), withVelocity: 120, thenHoldForDuration: 0.6)
        sleep(2); shot("title-stays")
        drag(0.75, 0.4); sleep(2); drag(0.4, 0.5); sleep(2); shot("title-scrolled")
        drag(0.3, 0.8); sleep(2); drag(0.3, 0.8); sleep(3); shot("search-again")
        at(0.5, 0.3).press(forDuration: 0.05, thenDragTo: at(0.5, 0.7)); sleep(3); shot("discover-again")
        at(0.5, 0.35).tap(); sleep(4); shot("big-card")
        at(0.5, 0.3).press(forDuration: 0.05, thenDragTo: at(0.45, 0.6), withVelocity: 500, thenHoldForDuration: 0.3)
        sleep(2); shot("into-the-card")
    }

    /// 0.8.1: opening the app while AniList can't be reached, which is what a
    /// phone sees until its connection is up. The shell beside the tests cuts
    /// it off and lets it through again.
    func test8Connection() {
        n = 300; continueAfterFailure = true
        signal("cut"); sleep(2)
        app.launch()
        tap("Agree and continue", wait: 8); sleep(1); shot("cut-1s")
        sleep(3); shot("cut-4s"); sleep(5); shot("cut-9s"); tree("tree-cut")
        signal("join")
        for i in 1...5 { sleep(5); shot("joined-\(i * 5)s") }
        app.terminate(); app.launch(); shot("second-start"); sleep(2); shot("second-start-2s")
        app.terminate(); signal("cut"); sleep(2)
        app.launch(); shot("third-start-cut"); sleep(9); shot("third-start-cut-9s")
        drag(0.75, 0.3); sleep(1); drag(0.75, 0.3); sleep(8); shot("third-start-further-down")
        at(0.879, 0.944).tap(); sleep(9); shot("search-cut")
        signal("join"); sleep(20); shot("search-joined")
        at(0.09, 0.09).tap(); sleep(3); shot("discover-joined")
    }

    /// Videos from a computer and from a link, and what is done with them.
    func test9Videos() {
        n = 400; guard openShow() else { return }; shot("title")
        tap("Play", exact: true); sleep(2); shot("add"); tree("tree-add")
        // From a computer. The first episode starts at once.
        tap("From a computer"); sleep(2); shot("computer")
        tap("Add 3 videos", wait: 4); sleep(2); shot("which"); tree("tree-which")
        tap("Add 3 videos", wait: 4, last: true); sleep(8); shot("upright")
        wake(); shot("upright-controls"); tree("tree-upright")
        control("More options"); shot("upright-options")
        tap("Audio and subtitles", last: true); sleep(2); shot("upright-tracks"); tree("tree-tracks")
        tapHolding("Plain"); sleep(2); shot("upright-plain")
        tap("Close", exact: true, last: true); sleep(3); shot("upright-plain-subtitles")
        for _ in 0..<3 where !wide { wake(); tap("Full screen", wait: 2, exact: true); sleep(4) }
        sleep(4); shot("wide-plain-subtitles"); wake(); shot("wide-controls"); tree("tree-wide")
        control("Audio and subtitles"); shot("wide-tracks")
        tapHolding("Full subtitles"); sleep(1); tap("English", wait: 2); sleep(2); shot("wide-tracks-changed")
        beside(); sleep(5); shot("wide-styled-subtitles")
        control("Upscaling"); tap("Efficient", wait: 3); sleep(3); shot("wide-upscaled"); beside()
        control("Episodes"); shot("wide-episodes"); beside()
        wake(); tap("Next episode", wait: 3, exact: true); sleep(6); shot("second-episode"); wake(); shot("second-episode-controls")
        control("Audio and subtitles"); shot("second-episode-tracks"); beside()
        // It lasts 25 seconds, and then the third one starts.
        sleep(22); shot("by-itself"); wake(); shot("by-itself-controls")
        control("More options"); shot("wide-options")
        tap("Apple player and AirPlay", wait: 3); sleep(3); shot("apple-refuses")
        for _ in 0..<3 where wide { wake(); tap("Back", wait: 2, exact: true); sleep(4) }
        shot("upright-again"); toShow(); shot("title-after-player")
        drag(0.75, 0.35); sleep(2); shot("episodes"); tree("tree-episodes")
        // From a link.
        tap("Add videos", exact: true); sleep(2); shot("add-again")
        tap("Use a link"); sleep(2); shot("link")
        fill("https://", "127.0.0.1:8765/watch"); sleep(1); shot("link-typed")
        tap("Add video", wait: 3, exact: true); sleep(3); shot("link-web-page"); tree("tree-link")
        tap("Clear text", wait: 3, exact: true); sleep(1)
        fill("https://", "127.0.0.1:8765/Show%20-%2007.mp4", submit: true); sleep(12); shot("link-added")
        toShow(); shot("title-with-link")
        // Back to Discover, and on from there.
        for _ in 0..<4 where !named("My videos").exists { at(0.09, 0.09).tap(); sleep(3) }
        shot("discover-continue"); tree("tree-discover")
        tap("My videos", wait: 4, exact: true); sleep(3); shot("my-videos")
        tapHolding("Frieren", "video"); sleep(3); shot("my-videos-show"); tree("tree-my-videos-show")
        tapHolding("7. "); sleep(8); shot("link-plays")
        control("More options"); shot("link-options")
        tap("Apple player and AirPlay", wait: 3); sleep(5); shot("apple"); tree("tree-apple")
        for name in ["Close", "Done"] where named(name).exists { tap(name, wait: 2, exact: true) }
        sleep(3); shot("apple-closed")
        for _ in 0..<4 where !starts("More for episode") { wake(); tap("Back", wait: 2, exact: true); sleep(3) }
        tap("More for episode 7", wait: 3); sleep(2); shot("my-videos-link-menu")
        tap("Download", wait: 3, exact: true, last: true); sleep(1); shot("my-videos-downloading"); sleep(5); shot("my-videos-downloaded")
        tap("More for episode 2", wait: 3); sleep(2); shot("my-videos-menu")
        tap("Delete", wait: 3, exact: true, last: true); sleep(2); shot("my-videos-delete")
        tap("Delete", wait: 3, exact: true, last: true); sleep(3); shot("my-videos-deleted")
        // Everything is still there after a restart.
        app.terminate(); app.launch(); sleep(6); drag(0.7, 0.45); sleep(2); shot("restarted"); tree("tree-restarted")
        tapHolding("Frieren", "Episode"); sleep(8); shot("restarted-plays")
    }

    /// A link: adding it, Apple's player and the way out of it, downloading it,
    /// and deleting a video.
    func test11Links() {
        n = 600; guard openShow() else { return }
        addThree(); toShow(); shot("title-after-player")
        drag(0.75, 0.35); sleep(2)
        tap("Add videos", exact: true); sleep(2)
        tap("Use a link"); sleep(2)
        fill("https://", "127.0.0.1:8765/Show%20-%2007.mp4", submit: true)
        for _ in 0..<10 where named("Use a link").exists { sleep(2) }
        shot("link-added"); toShow()
        for _ in 0..<4 where !named("My videos").exists { tap("Back", wait: 2, exact: true); sleep(3) }
        tap("My videos", wait: 4, exact: true); sleep(3)
        tapHolding("Frieren", "video"); sleep(3); shot("my-videos-show")
        tapHolding("7. "); sleep(8); shot("link-plays")
        control("More options")
        tap("Apple player and AirPlay", wait: 3); sleep(8); shot("apple")
        // It hides its buttons after a moment.
        for _ in 0..<6 where !starts("4 videos") {
            if !named("Close").exists { at(0.5, 0.25).tap(); usleep(700_000) }
            if named("Close").exists { tap("Close", wait: 1, exact: true) }
            sleep(3)
        }
        shot("apple-closed")
        toList(); tap("More for episode 7", wait: 5); sleep(2); shot("link-menu")
        tap("Download", wait: 5, exact: true, last: true); sleep(1); shot("downloading")
        for _ in 0..<12 where !holding("7. ", " MB") && !holding("7. ", " KB") { sleep(1) }
        sleep(3); shot("downloaded"); tree("tree-downloaded")
        tapHolding("7. "); sleep(8); shot("downloaded-plays")
        toList(); tap("More for episode 2", wait: 5); sleep(2); shot("delete-menu")
        tap("Delete", wait: 5, exact: true, last: true); sleep(2); shot("delete-asks"); tree("tree-delete-asks")
        tap("Delete", wait: 5, exact: true, last: true); sleep(3); shot("deleted"); tree("tree-deleted")
        app.terminate(); app.launch(); sleep(8)
        for _ in 0..<4 where !named("My videos").exists { sleep(3) }
        tap("My videos", wait: 4, exact: true); sleep(3); shot("restarted-my-videos")
        tapHolding("Frieren", "video"); sleep(3); shot("restarted-my-videos-show")
    }

    /// From the player back to the list in My videos.
    private func toList() {
        for _ in 0..<5 where !starts("More for episode") { wake(); tap("Back", wait: 2, exact: true); sleep(3) }
    }

    /// The way out of full screen: with the phone upright all along, held on its
    /// side to watch, and turned without full screen.
    func test12Turning() {
        n = 700; guard openShow() else { return }
        addThree(); hold(); shot("upright")
        func side() -> String { wide ? "wide" : "upright" }
        func leave(_ name: String) {
            for _ in 0..<4 {
                wake()
                if tap("Back", wait: 2, exact: true) { break }
            }
            usleep(400_000); shot("\(name)-at-once-\(side())")
            sleep(4); shot("\(name)-later-\(side())")
        }
        intoFullScreen(); shot("full-screen-\(side())")
        leave("out")
        toShow(); shot("show-\(side())")
        XCUIDevice.shared.orientation = .portrait; sleep(2)
        // As most people watch: the phone is turned as well.
        play(); sleep(6); hold()
        intoFullScreen(); XCUIDevice.shared.orientation = .landscapeLeft; sleep(3); shot("held-sideways-\(side())")
        leave("sideways-out")
        // Full screen again without the phone being turned in between.
        hold(); intoFullScreen(); shot("sideways-in-again-\(side())")
        leave("sideways-out-again")
        toShow(); shot("sideways-show-\(side())")
        play(); sleep(6); hold(); shot("sideways-player-\(side())")
        XCUIDevice.shared.orientation = .portrait; sleep(3); shot("held-upright-\(side())")
        // Turned by hand, without the button.
        XCUIDevice.shared.orientation = .landscapeRight; sleep(3); shot("turned-\(side())")
        XCUIDevice.shared.orientation = .portrait; sleep(3); shot("turned-back-\(side())")
        // Twice back, quickly.
        intoFullScreen(); wake()
        tap("Back", wait: 2, exact: true); tap("Back", wait: 2, exact: true); sleep(4); shot("left-\(side())")
    }

    /// Leaving full screen with the phone held sideways, as most people watch:
    /// the app stays upright until the phone is upright too, and then turns with
    /// it again.
    func test14Sideways() {
        n = 900; guard openShow() else { return }
        addThree(); hold(); shot("upright")
        func side() -> String { wide ? "wide" : "upright" }
        intoFullScreen(); XCUIDevice.shared.orientation = .landscapeLeft; sleep(3); shot("held-sideways-\(side())")
        for _ in 0..<4 {
            wake()
            if tap("Back", wait: 2, exact: true) { break }
        }
        sleep(1); shot("out-\(side())")
        sleep(4); shot("out-later-\(side())")
        toShow(); shot("show-\(side())")
        XCUIDevice.shared.orientation = .portrait; sleep(3); shot("held-upright-\(side())")
        play(); sleep(6); hold()
        XCUIDevice.shared.orientation = .landscapeRight; sleep(3); shot("turned-\(side())")
        XCUIDevice.shared.orientation = .portrait; sleep(3); shot("turned-back-\(side())")
    }

    /// What iOS opens over the app has the mode chosen in the app, not the one
    /// of the phone, which is dark here.
    func test13Light() {
        n = 800; open()
        bar("Settings", at: 0.6); shot("settings")
        tap("Appearance"); sleep(2)
        tap("Theme"); sleep(1); shot("modes"); tap("Light", exact: true); sleep(2); shot("light")
        guard openShow() else { return }
        shot("title"); drag(0.75, 0.35); sleep(2)
        tap("Add videos", exact: true); sleep(2); shot("sheet")
        tap("Choose from Files"); sleep(3)
        _ = named("Recents").waitForExistence(timeout: 90); sleep(3); shot("files")
    }

    /// Videos from Apple's Files and Photos. Both windows belong to other apps,
    /// but once they are there, the names in them can be found.
    func test10Pickers() {
        n = 500; guard openShow() else { return }
        drag(0.75, 0.35); sleep(2)
        tap("Add videos", exact: true); sleep(2)
        tap("Choose from Files"); sleep(3)
        // Its first start takes a new phone some minutes.
        let came = named("Browse").waitForExistence(timeout: 300); sleep(3)
        shot(came ? "files" : "files-never-came")
        // On a new phone, what Files lists is drawn up to a minute late, and a
        // tap before that hits nothing.
        for step in 1...20 where inFiles("Show - 02").count == 0 {
            if inFiles("Starumi").count > 0 { hit(inFiles("Starumi")) }
            else if step % 4 == 1 {
                if starts("On My iPhone") { tap("On My iPhone", wait: 3, last: true) }
                else { tap("Browse", wait: 3, exact: true, last: true) }
            }
            sleep(8)
            if step % 3 == 0 { shot("files-step-\(step)"); tree("tree-files-step-\(step)") }
        }
        sleep(25); shot("files-folder"); tree("tree-files-folder")
        // The second video and its subtitles.
        for _ in 0..<4 {
            hit(inFiles("Show - 02"), all: true); sleep(8)
            if named("Open").exists && named("Open").isEnabled { break }
        }
        shot("files-chosen"); tree("tree-files-chosen")
        if named("Open").exists { tap("Open", wait: 2, exact: true, last: true) } else { at(0.905, 0.114).tap() }
        added("files")
        tap("Add videos", exact: true); sleep(2)
        tap("Choose from Photos")
        _ = starts("Video,", within: 120); sleep(2); shot("photos")
        if !tapHolding("Video,") { at(0.17, 0.42).tap() }
        sleep(2); shot("photos-chosen")
        tap("Done", wait: 5, exact: true, last: true)
        added("photos")
        // Both play, the one from Files with its subtitles.
        tap("The Journey"); sleep(10); shot("from-photos-plays"); toShow()
        tap("It Didn"); sleep(8); shot("from-files-plays"); hold()
        control("More options"); tap("Audio and subtitles", last: true); sleep(2); shot("from-files-tracks")
    }

    /// Modules: adding one by its link, signing in, trying it, and playing from
    /// its server, also with Apple's player, which has to sign in as well. The
    /// server is the one in Site, whose log says who asked for what.
    func test15Modules() {
        n = 1000; open()
        toModules(); shot("modules-empty"); tree("tree-modules-empty")
        tap("Add a module"); sleep(2); shot("add")
        fill("https://", "127.0.0.1:8765/modules/jellyfin.json"); shot("link-typed")
        // On a busy Mac the server beside the phone may take too long at first.
        for _ in 0..<6 where !starts("Plays from", within: 1) {
            tap("Continue", wait: 3, exact: true, last: true); _ = starts("Plays from", within: 15)
        }
        shot("preview"); tree("tree-preview")
        for _ in 0..<3 where !starts("Sign in to", within: 1) {
            tap("Continue", wait: 5, exact: true, last: true); _ = starts("Sign in to", within: 6)
        }
        shot("sign-in"); tree("tree-sign-in")
        signIn()
        // The server has no https, so somebody has to agree to go on.
        for _ in 0..<5 where !named("Connect").exists && !holding("Jellyfin", "On") {
            if starts("Sign in", within: 1) && !starts("Connect without", within: 12) { tap("Sign in", wait: 2, exact: true, last: true) }
        }
        shot("doubt"); tree("tree-doubt")
        if named("Connect").exists { tap("Connect", wait: 2, exact: true) }
        for _ in 0..<10 where !holding("Jellyfin", "On") { sleep(2) }
        shot("added"); tree("tree-added")
        tapHolding("Jellyfin", "On"); sleep(2); shot("module"); tree("tree-module")
        tap("Test it"); sleep(6); shot("tested"); tree("tree-tested")
        // This starts the app again, so it also shows what the Keychain kept.
        guard openShow() else { return }
        sleep(3); shot("show"); drag(0.75, 0.35); sleep(2); shot("episodes"); tree("tree-episodes")
        if !holding("Episode 1.", "Play") {
            tapHolding("Episode 1."); sleep(4); shot("asks-again"); tree("tree-asks-again")
            if named("API key").exists { signIn(); sleep(4) }
        } else {
            tapHolding("Episode 1.", "Play")
        }
        sleep(10); shot("plays"); tree("tree-plays")
        // The server beside the phone may have been too busy to answer.
        for _ in 0..<3 where starts("Can't play", within: 1) || starts("Can’t play", within: 1) {
            shot("cant-play"); tap("Try again", exact: true); sleep(12); shot("tried-again")
        }
        hold(); shot("held")
        control("More options"); shot("options")
        tap("Audio and subtitles", last: true); sleep(2); shot("tracks"); tree("tree-tracks")
        tapHolding("German"); sleep(2); shot("tracks-german")
        tap("Close", exact: true, last: true); sleep(3); shot("german")
        intoFullScreen(); shot("wide"); control("Episodes"); shot("wide-episodes"); tree("tree-wide-episodes"); beside()
        wake(); tap("Next episode", wait: 3, exact: true); sleep(9); shot("second"); hold(); shot("second-held")
        // Apple's player goes on where this one was.
        control("More options")
        tap("Apple player and AirPlay", wait: 3); sleep(6); shot("apple"); sleep(4); shot("apple-later"); tree("tree-apple")
        for _ in 0..<6 where !starts("Overview") {
            if !named("Close").exists { at(0.5, 0.25).tap(); usleep(700_000) }
            if named("Close").exists { tap("Close", wait: 1, exact: true) }
            sleep(3)
        }
        shot("apple-closed"); toShow(); shot("show-again"); tree("tree-show-again")
        // The server has six episodes, and this is one more.
        for _ in 0..<8 {
            let row = holdingAll(["Episode 7."]).firstMatch
            if row.exists, let f = try? row.snapshot().frame, f.midY < app.frame.height * 0.8 { break }
            drag(0.7, 0.45); sleep(2)
        }
        tapHolding("Episode 7."); sleep(5); shot("seventh"); tree("tree-seventh")
        tap("From a module", wait: 3); sleep(5); shot("play-from"); tree("tree-play-from")
        tap("Close", exact: true, last: true); sleep(2)
        for _ in 0..<5 where !named("Settings").exists { at(0.09, 0.09).tap(); sleep(3) }
        toModules(); shot("modules"); tapHolding("Jellyfin", "On"); sleep(2)
        drag(0.75, 0.3); sleep(2); shot("module-end")
        tap("Delete module"); sleep(2); shot("delete-asks")
        tap("Delete", wait: 3, exact: true, last: true); sleep(3); shot("deleted"); tree("tree-deleted")
    }

    /// A module made for Sora, whose script runs in the JavaScript engine of the
    /// phone: from its link to the video and to another stream of it.
    func test16Scripts() {
        n = 1100; open()
        toModules(); shot("modules-empty"); tree("tree-modules-empty")
        tap("Add a module"); sleep(2); shot("add")
        fill("https://", "127.0.0.1:8765/modules/jellyfin.json"); shot("link-typed")
        // On a busy Mac the server beside the phone may take too long at first.
        for _ in 0..<6 where !starts("Plays from", within: 1) {
            tap("Continue", wait: 3, exact: true, last: true); _ = starts("Plays from", within: 15)
            shot("continued")
        }
        shot("preview"); tree("tree-preview")
        for _ in 0..<3 where !holding("Jellyfin", "On") {
            tap("Add module", wait: 3, exact: true, last: true); sleep(4)
        }
        shot("added"); tree("tree-added")
        tapHolding("Jellyfin", "On"); sleep(2); shot("module"); tree("tree-module")
        for _ in 0..<3 where !starts("It works", within: 1) {
            tap("Test it"); _ = starts("It works", within: 20); shot("tested")
        }
        tree("tree-tested")
        XCTAssert(starts("It works", within: 1), "The script doesn't work")
        // This starts the app again, so the module comes from the phone now.
        guard openShow() else { return }
        sleep(4); shot("show"); drag(0.75, 0.35); sleep(2); shot("episodes"); tree("tree-episodes")
        XCTAssert(holding("Episode 1.", "Play"), "The show has no episodes")
        tapHolding("Episode 1."); sleep(10); shot("plays"); tree("tree-plays")
        for _ in 0..<3 where starts("Can't play", within: 1) || starts("Can’t play", within: 1) {
            shot("cant-play"); tap("Try again", exact: true); sleep(12); shot("tried-again")
        }
        hold(); shot("held")
        control("More options"); shot("options"); tree("tree-options")
        tap("Stream", wait: 3); sleep(2); shot("streams"); tree("tree-streams")
        tapHolding("720p"); sleep(8); shot("other-stream"); tree("tree-other-stream")
        hold(); shot("other-held")
        control("More options"); shot("options-again"); tree("tree-options-again")
        XCTAssert(holding("Stream", "720p"), "It is still the first stream")
        tap("Audio and subtitles", last: true); sleep(2); shot("tracks"); tree("tree-tracks")
        tap("Close", exact: true, last: true); sleep(2)
        intoFullScreen(); shot("wide")
        control("More options"); shot("wide-options"); tree("tree-wide-options"); beside()
        wake(); tap("Next episode", wait: 3, exact: true); sleep(9); shot("second"); tree("tree-second")
        // Without the server there is no video, and something has to be said.
        toShow(); shot("show-again")
        signal("off"); sleep(3)
        for _ in 0..<4 where !holding("Episode 3.") { drag(0.7, 0.45); sleep(2) }
        tapHolding("Episode 3."); sleep(12); shot("server-off"); tree("tree-server-off")
        signal("on")
    }

    /// Writes down which buttons there are, and where.
    private func note(_ text: String) {
        let found = ["Back", "More options", "Next episode", "Full screen", "Close", "Close options", "Play", "Pause", "Overview"].compactMap { name -> String? in
            let all = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name))
            let count = all.count
            guard count > 0 else { return nil }
            let f = (try? all.firstMatch.snapshot().frame) ?? .zero
            return "\(name) x\(count) at \(Int(f.midX)),\(Int(f.midY))"
        }
        print("NOTE \(text): \(Int(app.frame.width))x\(Int(app.frame.height)) \(found.joined(separator: " | "))")
        shot(text)
    }

    /// Presses a button of the player as soon as it is there.
    private func press(_ label: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        if !button.exists { at(0.3, wide ? 0.3 : 0.12).tap() }
        let there = button.waitForExistence(timeout: 3)
        print("NOTE press \(label): there \(there), \(there ? "\(button.frame)" : "")")
        if there { button.tap() }
        usleep(500_000)
    }

    /// Whether the buttons still work after a pane was closed with a tap beside
    /// it. Ends on the page of the show, if they do.
    private func pressAround(_ name: String, pane: Bool) {
        hold(); note("\(name) held")
        intoFullScreen(); note("\(name) wide")
        if pane {
            control("More options"); note("\(name) options")
            beside(); note("\(name) beside"); sleep(5); note("\(name) rested")
        }
        press("Next episode"); sleep(6); note("\(name) next")
        hold()
        for i in 1...4 where !starts("Overview") {
            press("Back"); sleep(4); note("\(name) back \(i)")
        }
        print("NOTE \(name) ended on the page of the show: \(starts("Overview"))")
    }

    /// A button of the player at a place that is known. They hide after four
    /// seconds, and a busy Mac takes longer than that to find one by its name.
    private func quick(_ x: CGFloat, _ y: CGFloat) {
        sleep(5)
        at(0.3, wide ? 0.3 : 0.12).tap(); usleep(700_000)
        at(x, y).tap()
    }

    /// From the link of a module to the way back, on the version that goes out.
    func test19Final() {
        n = 1400; open(); toModules()
        tap("Add a module"); sleep(2)
        fill("https://", "127.0.0.1:8765/modules/jellyfin.json")
        for _ in 0..<6 where !starts("Plays from", within: 1) {
            tap("Continue", wait: 3, exact: true, last: true); _ = starts("Plays from", within: 15)
        }
        for _ in 0..<3 where !holding("Jellyfin", "On") { tap("Add module", wait: 3, exact: true, last: true); sleep(4) }
        shot("added")
        guard openShow() else { return }
        sleep(4); play(); sleep(10); shot("plays"); hold()
        control("More options"); tap("Stream", wait: 3); sleep(2); shot("streams"); tapHolding("720p"); sleep(8); shot("other-stream")
        hold(); intoFullScreen(); control("More options"); shot("wide-options"); beside()
        quick(0.884, 0.774); sleep(9); shot("second")
        hold(); quick(0.111, 0.092); sleep(5); shot("upright")
        XCTAssertFalse(wide, "Back didn't leave full screen")
        quick(0.080, 0.103); sleep(5); shot("show-again"); tree("tree-show-again")
        XCTAssert(starts("Overview", within: 5), "Back didn't lead to the show")
        // A server that has had enough, and then thinks better of it.
        signal("off"); sleep(1); drag(0.75, 0.35); sleep(2)
        tapHolding("Episode 3."); sleep(10); shot("server-off"); tree("tree-server-off")
        XCTAssert(starts("The server refused", within: 5), "It doesn't say what is wrong")
        signal("on"); sleep(1); tap("Try again", wait: 4, exact: true, last: true); sleep(10); shot("server-on")
    }

    /// A module that never comes to an end, beside one that works.
    func test20Endless() {
        n = 1500; open(); toModules()
        // The endless one comes first, so that the other is the last to start.
        for (file, name) in [("endless", "Endless"), ("jellyfin", "Jellyfin")] {
            tap("Add a module"); sleep(2)
            fill("https://", "127.0.0.1:8765/modules/\(file).json")
            for _ in 0..<6 where !starts("Plays from", within: 1) {
                tap("Continue", wait: 3, exact: true, last: true); _ = starts("Plays from", within: 15)
            }
            for _ in 0..<3 where !holding(name, "On") { tap("Add module", wait: 3, exact: true, last: true); sleep(4) }
        }
        shot("both")
        guard openShow() else { return }
        // It is asked as soon as the page is open, and stopped after ten seconds.
        sleep(5); shot("show"); drag(0.75, 0.35); sleep(2); shot("episodes"); sleep(20)
        print("NOTE the app is still there: \(app.state == .runningForeground)")
        XCTAssertEqual(app.state, .runningForeground, "The app has ended")
        shot("after-the-limit")
        tapHolding("Episode 1."); sleep(25); shot("plays"); tree("tree-plays")
        print("NOTE the app is still there: \(app.state == .runningForeground)")
        XCTAssertEqual(app.state, .runningForeground, "The app has ended")
        XCTAssert(holding("Episode 1", "Playing"), "Nothing plays")
        open(); toModules()
        tapHolding("Endless", "On"); sleep(2); tap("Test it")
        _ = starts("It finds no shows", within: 40); shot("tested-endless"); tree("tree-tested-endless")
        XCTAssert(holding("went on for too long"), "It doesn't say what is wrong")
        open(); toModules()
        tapHolding("Jellyfin", "On"); sleep(2); tap("Test it")
        _ = starts("It works", within: 40); shot("tested-jellyfin"); tree("tree-tested-jellyfin")
        XCTAssert(starts("It works", within: 1), "The other one doesn't work any more")
    }

    /// A module whose site is like many real ones.
    func test21Wild() {
        n = 1600; open(); toModules()
        tap("Add a module"); sleep(2)
        fill("https://", "127.0.0.1:8765/modules/wild.json")
        for _ in 0..<6 where !starts("Plays from", within: 1) {
            tap("Continue", wait: 3, exact: true, last: true); _ = starts("Plays from", within: 15)
        }
        for _ in 0..<3 where !holding("Wild", "On") { tap("Add module", wait: 3, exact: true, last: true); sleep(4) }
        guard openShow() else { return }
        sleep(4); drag(0.75, 0.35); sleep(2)
        tapHolding("Episode 2."); sleep(20); shot("encrypted-parts"); tree("tree-encrypted-parts")
        XCTAssertFalse(starts("Can't play", within: 1) || starts("Can\u{2019}t play", within: 1), "Parts named like pictures don't play")
        guard openShow() else { return }
        sleep(4); drag(0.75, 0.35); sleep(2)
        tapHolding("Episode 1."); sleep(8); shot("moves-on"); sleep(16); shot("second-server"); tree("tree-second-server")
        XCTAssertFalse(starts("Can't play", within: 1) || starts("Can\u{2019}t play", within: 1), "It stops at the server that is down")
    }

    /// What is new in 1.0.
    func test22One() {
        n = 1800; open()
        bar("Settings", at: 0.6); tap("Appearance"); sleep(2); shot("appearance")
        tap("Theme"); sleep(2); shot("theme-menu"); tap("Light", exact: true, last: true); sleep(2); shot("soft-white")
        tap("True white"); sleep(2); shot("true-white"); tap("True white"); sleep(1)
        tap("Theme"); sleep(2); tap("Dark", exact: true, last: true); sleep(2)
        open(); toModules()
        tap("Add a module"); sleep(2)
        fill("https://", "127.0.0.1:8765/modules/jellyfin.json")
        for _ in 0..<6 where !starts("Plays from", within: 1) {
            tap("Continue", wait: 3, exact: true, last: true); _ = starts("Plays from", within: 15)
        }
        for _ in 0..<3 where !holding("Jellyfin", "On") { tap("Add module", wait: 3, exact: true, last: true); sleep(4) }
        guard openShow() else { return }
        drag(0.75, 0.35); sleep(2); shot("episodes")
        tap("Search episodes"); sleep(2); app.typeText("magic"); sleep(2); shot("episode-search")
        tap("Close search"); sleep(1)
        tapHolding("Episode 1."); sleep(9); shot("opening"); tree("tree-opening")
        XCTAssert(named("Skip opening").exists, "There is no button to skip the opening")
        intoFullScreen(); shot("wide"); hold(); shot("wide-held"); sleep(6); shot("wide-alone")
        control("Colour"); shot("colour"); tap("Vivid", exact: true); sleep(1); shot("vivid"); beside(); sleep(1)
        for _ in 0..<4 where !named("Skip opening").exists { at(0.3, 0.3).tap(); sleep(1) }
        tap("Skip opening", exact: true); sleep(5); shot("skipped"); at(0.3, 0.3).tap(); sleep(1); shot("after-opening")
        XCTAssertFalse(named("Skip opening").exists, "The opening wasn't skipped")
        control("Upscaling"); shot("upscaling"); tap("Quality"); sleep(6); shot("quality"); beside()
        for _ in 0..<4 where wide { wake(); tap("Back", wait: 2, exact: true); sleep(3) }
        sleep(4); shot("below"); drag(0.8, 0.5); sleep(1); shot("below-down")
        app.launch(); sleep(6); bar("Settings", at: 0.6); drag(0.75, 0.35); sleep(1); tap("About Starumi"); sleep(2); shot("about")
    }

    /// Changes looks and levels over and over, for a film that shows whether the
    /// picture ever goes black.
    func test23Flash() {
        n = 1900; guard openShow() else { return }
        addThree(); intoFullScreen(); sleep(2); shot("wide")
        control("Colour"); shot("looks")
        for round in 1...4 {
            for look in ["Natural", "Crisp", "Vivid", "Original"] {
                print("NOTE \(Date().timeIntervalSince1970) look \(look) \(round)")
                tap(look, wait: 2, exact: true); usleep(900_000)
            }
        }
        shot("after-looks"); beside()
        control("Upscaling"); shot("levels")
        for round in 1...3 {
            for level in ["Quality", "Efficient", "Off"] {
                print("NOTE \(Date().timeIntervalSince1970) level \(level) \(round)")
                tap(level, wait: 2); sleep(2)
            }
        }
        shot("after-levels"); beside()
    }

    /// The small window of iOS: from its button, and by itself on the way out.
    /// Only a simulated iPad has one.
    func test24Small() {
        n = 2000; guard openShow() else { return }
        addThree(); wake(); shot("upright-controls"); tree("tree-upright")
        tap("Picture in picture", wait: 4, exact: true); sleep(4); shot("small"); tree("tree-small")
        XCUIDevice.shared.press(.home); sleep(4); shot("small-at-home"); sleep(4); shot("small-at-home-later")
        app.activate(); sleep(5); shot("back-in-the-app")
        if named("Bring it back").exists { tap("Bring it back", exact: true); sleep(4) }
        shot("large"); wake(); shot("large-controls")
        if named("Play").exists { tap("Play", exact: true); sleep(1) }
        XCUIDevice.shared.press(.home); sleep(4); shot("by-itself"); sleep(5); shot("by-itself-later")
        app.activate(); sleep(5); shot("returned"); sleep(3); shot("returned-later")
        wake(); tap("Next episode", wait: 3, exact: true); sleep(7); shot("next")
        XCUIDevice.shared.press(.home); sleep(5); shot("next-by-itself"); app.activate(); sleep(4)
        wake(); tap("Full screen", wait: 2, exact: true); sleep(4); shot("wide")
    }

    /// Bringing a look in from a file, and sharing it.
    func test25Looks() {
        n = 2100; guard openShow() else { return }
        addThree(); wake(); shot("upright"); intoFullScreen(); wake(); shot("wide")
        control("Colour"); shot("looks"); tree("tree-looks")
        for _ in 0..<2 { at(0.75, 0.85).press(forDuration: 0.05, thenDragTo: at(0.75, 0.3)); sleep(1) }
        shot("looks-end"); tapHolding("Import a look"); sleep(5); shot("files"); tree("tree-files")
        if named("Browse").exists { tap("Browse", exact: true, last: true); sleep(3); shot("browse") }
        if holding("On My iPhone") { tapHolding("On My iPhone"); sleep(3); shot("on-my-iphone") }
        if !holding("Glowing") { tapHolding("Starumi"); sleep(3); shot("folder") }
        tapHolding("Glowing"); sleep(5); shot("imported"); tree("tree-imported")
        for _ in 0..<2 { at(0.75, 0.85).press(forDuration: 0.05, thenDragTo: at(0.75, 0.3)); sleep(1) }
        shot("own-look"); tapHolding("Share look"); sleep(5); shot("share"); tree("tree-share")
        for name in ["Close", "Cancel"] where named(name).exists { tap(name, wait: 2, exact: true); break }
        sleep(2); shot("shared"); beside(); shot("glows")
        settingsOfPlayer()
    }

    /// The style of the subtitles, upright and in full screen.
    func test26Style() {
        n = 2200; guard openShow() else { return }
        addThree(); hold()
        control("More options"); tap("Audio and subtitles", last: true); sleep(2)
        tapHolding("Subtitle style"); sleep(2); shot("upright-style"); tree("tree-style")
        tap("Glow", exact: true); sleep(2); shot("upright-glow")
        tap("Yellow", exact: true); sleep(2); shot("upright-yellow")
        tap("Close", exact: true, last: true); sleep(3); shot("upright-closed")
        control("More options"); tap("Audio and subtitles", last: true); sleep(2)
        tapHolding("Subtitle style"); sleep(2); tap("Classic", exact: true); sleep(2)
        tap("Close", exact: true, last: true); sleep(3); shot("upright-classic-again")
        intoFullScreen(); control("Audio and subtitles")
        at(0.75, 0.85).press(forDuration: 0.05, thenDragTo: at(0.75, 0.3)); sleep(1)
        tapHolding("Subtitle style"); sleep(2); shot("wide-style")
        tap("Shadow", exact: true); sleep(2); shot("wide-shadow"); beside(); sleep(5); shot("wide")
        toShow(); drag(0.75, 0.35); sleep(2); shot("episodes")
        tap("More for episode 1", exact: true); sleep(2); shot("episode-menu")
    }

    private func settingsOfPlayer() {
        XCUIDevice.shared.press(.home); sleep(3); shot("left"); app.activate(); sleep(5); shot("came-back"); sleep(3); shot("came-back-later")
    }

    /// With videos of one's own, so without any module.
    func test17Own() {
        n = 1200; guard openShow() else { return }
        addThree(); pressAround("own", pane: false)
        for _ in 0..<4 where !starts("Overview") { wake(); tap("Back", wait: 2, exact: true); sleep(3) }
        play(); sleep(8); pressAround("own-pane", pane: true)
    }

    func test18Module() {
        n = 1300; open(); toModules()
        tap("Add a module"); sleep(2)
        fill("https://", "127.0.0.1:8765/modules/jellyfin.json")
        for _ in 0..<6 where !starts("Plays from", within: 1) {
            tap("Continue", wait: 3, exact: true, last: true); _ = starts("Plays from", within: 15)
        }
        for _ in 0..<3 where !holding("Jellyfin", "On") { tap("Add module", wait: 3, exact: true, last: true); sleep(4) }
        guard openShow() else { return }
        sleep(4); play(); sleep(10); pressAround("module", pane: true)
        for _ in 0..<4 where !starts("Overview") { wake(); tap("Back", wait: 2, exact: true); sleep(3) }
        play(); sleep(10); hold()
        control("More options"); tap("Stream", wait: 3); sleep(2); tapHolding("720p"); sleep(8)
        note("other stream"); pressAround("stream", pane: true)
    }

    private func toModules() {
        bar("Settings", at: 0.6); tap("Modules"); sleep(2)
    }

    /// With the key of the server in Site.
    private func signIn() {
        // The key at the bottom right goes on to the next field.
        fill("Server address", "https://127.0.0.1:8765", submit: true); sleep(2); shot("address-typed")
        if !app.keyboards.firstMatch.exists { shot("no-next-field"); tap("API key"); sleep(2) }
        // Nobody can see what is in a field for a secret, a test neither.
        app.typeText("0123456789abcdef"); sleep(1); shot("key-typed")
        app.typeText("\n"); sleep(5)
    }

    /// Waits until the video that was chosen is there, and adds it.
    private func added(_ from: String) {
        let there = named("Add video").waitForExistence(timeout: 120); sleep(1)
        shot(there ? "\(from)-which" : "\(from)-stuck"); tree("tree-\(from)-which")
        if there { tap("Add video", wait: 2, exact: true) }
        for _ in 0..<15 where named("Add video").exists { sleep(1) }
        toShow(); sleep(1); shot("\(from)-added"); tree("tree-\(from)-added")
    }

    /// What Files shows with these words in its name.
    private func inFiles(_ words: String) -> XCUIElementQuery {
        app.cells.matching(NSPredicate(format: "label CONTAINS %@ OR identifier CONTAINS %@", words, words))
    }

    private func hit(_ those: XCUIElementQuery, all: Bool = false) {
        let frames = (0..<(all ? those.count : min(1, those.count))).compactMap { try? those.element(boundBy: $0).snapshot().frame }
        for f in frames {
            // On the picture. The name beneath it doesn't open anything.
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.minY + f.height * 0.3)).tap()
            sleep(2)
        }
    }

    /// By way of Search. The app may still be busy with its first start, so
    /// every step is tried again until it has worked. False when it never does,
    /// and then there is no point in going on.
    private func openShow() -> Bool {
        // Without this the phone doesn't know which way up it is, and an app that
        // was turned stays that way.
        XCUIDevice.shared.orientation = .portrait
        open()
        for _ in 0..<4 {
            if !named("Filters").exists { bar("Search", at: 0.83); sleep(1) }
            fill("Shows and films", "frieren", submit: true)
            if starts("Frieren: Beyond", within: 20) {
                tap("Frieren: Beyond", wait: 2)
                if starts("Overview", within: 15) { sleep(3); return true }
            }
        }
        shot("no-show"); tree("tree-no-show")
        XCTFail("The show didn't open")
        return false
    }

    /// The three videos from the computer. The first one starts to play.
    private func addThree() {
        tap("Play", exact: true); sleep(2)
        tap("From a computer"); sleep(2)
        tap("Add 3 videos", wait: 6); sleep(2)
        tap("Add 3 videos", wait: 6, last: true); sleep(8)
    }

    /// Holds the video, so that nothing moves on by itself.
    private func hold() {
        for _ in 0..<5 where !named("Play").exists { wake(); tap("Pause", wait: 1, exact: true); sleep(1) }
    }

    private func intoFullScreen() {
        for _ in 0..<4 where !wide { wake(); tap("Full screen", wait: 2, exact: true); sleep(4) }
    }

    /// Types into the field called [label], and again if it didn't arrive. On a
    /// new phone, iOS puts a page of tips where the keyboard goes, which swallows
    /// what is typed.
    private func fill(_ label: String, _ text: String, submit: Bool = false) {
        for _ in 0..<3 {
            tap(label); sleep(2)
            if named("Continue").exists { shot("tips"); tap("Continue", wait: 2, exact: true); sleep(2) }
            guard app.keyboards.firstMatch.waitForExistence(timeout: 8) else {
                shot("no-keyboard-for-\(label)")
                continue
            }
            app.typeText(text)
            let field = app.textFields.matching(NSPredicate(format: "value == %@", text)).firstMatch
            // Typed letters can take a busy phone a while.
            if field.waitForExistence(timeout: 20) {
                if submit { app.typeText("\n") }
                return
            }
            shot("not-typed"); tree("tree-not-typed")
            if named("Clear text").exists { tap("Clear text", wait: 1, exact: true); sleep(1) }
        }
    }

    /// Closes whatever is in front of the page of the show.
    private func toShow() {
        for _ in 0..<7 where !starts("Overview") {
            if named("Cancel").exists { tap("Cancel", wait: 1, exact: true, last: true) }
            else if named("More options").exists { tap("Back", wait: 1, exact: true) }
            else if named("Close").exists { tap("Close", wait: 1, exact: true, last: true) }
            else { wake(); tap("Back", wait: 2, exact: true) }
            sleep(3)
        }
    }

    private func starts(_ words: String, within seconds: Double = 0) -> Bool {
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
        return seconds > 0 ? first.waitForExistence(timeout: seconds) : first.exists
    }

    /// Asks the shell beside the tests for something the tests can't do.
    private func signal(_ name: String) {
        FileManager.default.createFile(atPath: "/tmp/lab-signals/\(name)", contents: Data())
    }

    /// Something whose label holds every one of [words].
    private func holdingAll(_ words: [String]) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSCompoundPredicate(
            andPredicateWithSubpredicates: words.map { NSPredicate(format: "label CONTAINS %@", $0) }))
    }

    private func holding(_ words: String...) -> Bool {
        holdingAll(words).firstMatch.waitForExistence(timeout: 2)
    }

    @discardableResult
    private func tapHolding(_ words: String...) -> Bool {
        let all = holdingAll(words)
        guard all.firstMatch.waitForExistence(timeout: 5),
              let f = try? all.element(boundBy: max(0, all.count - 1)).snapshot().frame else {
            shot("missing-\(words.joined(separator: "-"))")
            return false
        }
        if onPad { onScreen(app.windows.firstMatch.frame.minX + f.midX, f.midY).tap(); return true }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
        return true
    }

    private var wide: Bool { app.frame.width > app.frame.height }

    private func named(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Opens a pane with its button, which may go away before it is hit.
    private func control(_ label: String) {
        for _ in 0..<3 {
            wake(); tap(label, wait: 2)
            if named("Close").waitForExistence(timeout: 3) { break }
        }
        sleep(1)
    }

    /// Closes a pane with a tap next to it.
    private func beside() { at(0.2, 0.3).tap(); sleep(2) }

    /// Brings the controls back if they have gone.
    private func wake() {
        if !named("More options").exists { at(0.3, wide ? 0.3 : 0.12).tap(); usleep(700_000) }
    }
}
