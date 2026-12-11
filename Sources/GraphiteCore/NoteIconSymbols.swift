/**
 * File: NoteIconSymbols.swift
 * ---------------------------
 * Layer: Core
 * Description: The symbols a note's icon can be chosen from, in named groups, each an SF Symbol paired with the Lucide
 *              icon of Iconize's built-in pack that shows the same thing, so a note looks alike in Graphite and in
 *              Obsidian, on its page and on a map.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import Foundation

/// The symbols offered for a note's icon. Each is written as Iconize's name of its Lucide icon (`Li` and the
/// Lucide name in upper camel case), which Iconize draws from Obsidian's own Lucide set without a download. Every
/// Lucide name is one of Obsidian 1.15.1's icons (Docs/Map-view-todo.md section 2).
public enum NoteIconSymbols {
    /// One symbol: the SF Symbol Graphite draws and the Lucide icon Iconize draws.
    public struct Pairing: Hashable, Sendable {
        public let systemName: String
        public let lucideName: String

        /// The name Iconize writes and reads for the Lucide icon.
        public var iconizeName: String { Self.iconizePrefix + lucideName }

        /// The name Lucide itself gives the icon (`map-pin` for `MapPin`, `gamepad-2` for `Gamepad2`), which Obsidian's
        /// `setIcon` and the Maps plugin's `markerIcon` read.
        public var lucideIdentifier: String { Self.lucideIdentifier(ofLucideName: lucideName) }

        static let iconizePrefix = "Li"

        /// `lucideName` in Lucide's own spelling: a hyphen before each upper-case letter and before the digits that
        /// follow a letter, all in lower case.
        static func lucideIdentifier(ofLucideName lucideName: String) -> String {
            var identifier = ""
            var previous: Character?
            for character in lucideName {
                if let previous, character.isUppercase || (character.isNumber && previous.isLetter) { identifier.append("-") }
                identifier.append(contentsOf: character.lowercased())
                previous = character
            }
            return identifier
        }
    }

    /// A named group of symbols, as the picker shows them.
    public struct Category: Hashable, Sendable {
        public let title: String
        public let pairings: [Pairing]

        init(title: String, pairings: [(systemName: String, lucideName: String)]) {
            self.title = title
            self.pairings = pairings.map { pairing in Pairing(systemName: pairing.systemName, lucideName: pairing.lucideName) }
        }
    }

    /// The groups in the order the picker shows them: study and writing first, then subjects, then the rest.
    public static let categories: [Category] = [
        Category(title: "Study", pairings: [
            ("book.closed", "Book"), ("book", "BookOpen"), ("books.vertical", "Library"), ("graduationcap", "GraduationCap"),
            ("pencil", "Pencil"), ("highlighter", "Highlighter"), ("doc.text", "FileText"), ("note.text", "StickyNote"),
            ("list.bullet", "List"), ("checklist", "ListChecks"), ("checkmark.circle", "CircleCheck"), ("calendar", "Calendar"),
            ("clock", "Clock"), ("bookmark", "Bookmark"), ("tag", "Tag"), ("folder", "Folder"), ("lightbulb", "Lightbulb"),
            ("brain", "Brain"), ("questionmark.circle", "CircleHelp"), ("exclamationmark.triangle", "TriangleAlert"), ("star", "Star"),
            ("heart", "Heart"), ("flag", "Flag"), ("pin", "Pin"), ("pencil.and.ruler", "PencilRuler"), ("text.book.closed", "Notebook"),
            ("calendar.badge.clock", "CalendarClock"),
        ]),
        Category(title: "Subjects", pairings: [
            ("sum", "Sigma"), ("x.squareroot", "Radical"), ("percent", "Percent"), ("chart.bar", "ChartColumn"),
            ("chart.line.uptrend.xyaxis", "ChartLine"), ("atom", "Atom"), ("flask", "FlaskConical"), ("testtube.2", "TestTubes"),
            ("leaf", "Leaf"), ("globe", "Globe"), ("map", "Map"), ("building.columns", "Landmark"), ("cpu", "Cpu"),
            ("memorychip", "MemoryStick"), ("bolt", "Zap"), ("waveform", "AudioWaveform"),
            ("chevron.left.forwardslash.chevron.right", "Code"), ("terminal", "Terminal"), ("server.rack", "Server"),
            ("network", "Network"),
        ]),
        Category(title: "Everyday", pairings: [
            ("music.note", "Music"), ("paintpalette", "Palette"), ("camera", "Camera"), ("photo", "Image"), ("person", "User"),
            ("person.2", "Users"), ("bubble.left", "MessageCircle"), ("envelope", "Mail"), ("house", "House"), ("briefcase", "Briefcase"),
            ("cart", "ShoppingCart"), ("dollarsign.circle", "CircleDollarSign"), ("airplane", "Plane"), ("car", "Car"),
            ("fork.knife", "Utensils"), ("cup.and.saucer", "Coffee"), ("dumbbell", "Dumbbell"), ("trophy", "Trophy"), ("target", "Target"),
            ("sparkles", "Sparkles"), ("magnifyingglass", "Search"),
        ]),
        Category(title: "Places", pairings: [
            ("mappin", "MapPin"), ("mappin.and.ellipse", "MapPinned"), ("location", "Navigation"), ("safari", "Compass"),
            ("building", "Building"), ("building.2", "Building2"), ("storefront", "Store"), ("cross.case", "Hospital"), ("tent", "Tent"),
            ("signpost.right", "Signpost"), ("point.topleft.down.to.point.bottomright.curvepath", "Route"),
            ("parkingsign", "SquareParking"), ("fuelpump", "Fuel"), ("door.left.hand.open", "DoorOpen"), ("bed.double", "BedDouble"),
            ("bathtub", "Bath"), ("sofa", "Sofa"), ("lamp.desk", "LampDesk"), ("building.columns.circle", "University"),
            ("cablecar", "CableCar"),
        ]),
        Category(title: "Food and Drink", pairings: [
            ("birthday.cake", "Cake"), ("wineglass", "Wine"), ("takeoutbag.and.cup.and.straw", "CupSoda"),
            ("carrot", "Carrot"), ("popcorn", "Popcorn"), ("basket", "ShoppingBasket"), ("refrigerator", "Refrigerator"),
            ("microwave", "Microwave"), ("frying.pan", "CookingPot"), ("drop", "Droplet"),
        ]),
        Category(title: "Nature and Weather", pairings: [
            ("sun.max", "Sun"), ("moon", "Moon"), ("cloud", "Cloud"), ("cloud.rain", "CloudRain"), ("cloud.snow", "CloudSnow"),
            ("cloud.bolt", "CloudLightning"), ("snowflake", "Snowflake"), ("wind", "Wind"), ("umbrella", "Umbrella"),
            ("thermometer.medium", "Thermometer"), ("flame", "Flame"), ("mountain.2", "Mountain"), ("water.waves", "Waves"),
            ("tree", "TreeDeciduous"), ("camera.macro", "Flower"), ("rainbow", "Rainbow"), ("sunrise", "Sunrise"), ("sunset", "Sunset"),
            ("tornado", "Tornado"), ("globe.europe.africa", "Earth"),
        ]),
        Category(title: "Transport", pairings: [
            ("train.side.front.car", "TrainFront"), ("tram", "TramFront"), ("bus", "Bus"), ("bicycle", "Bike"), ("ferry", "Ship"),
            ("sailboat", "Sailboat"), ("truck.box", "Truck"), ("airplane.departure", "PlaneTakeoff"), ("airplane.arrival", "PlaneLanding"),
            ("scooter", "Scooter"), ("motorcycle", "Motorbike"), ("ev.charger", "PlugZap"), ("cone", "TrafficCone"),
            ("shoeprints.fill", "Footprints"), ("figure.stand", "PersonStanding"),
        ]),
        Category(title: "Activities", pairings: [
            ("ticket", "Ticket"), ("film", "Film"), ("movieclapper", "Clapperboard"), ("theatermasks", "Theater"),
            ("gamecontroller", "Gamepad2"), ("dice", "Dices"), ("puzzlepiece", "Puzzle"), ("medal", "Medal"), ("volleyball", "Volleyball"),
            ("mic", "Mic"), ("headphones", "Headphones"), ("guitars", "Guitar"), ("pianokeys", "Piano"), ("party.popper", "PartyPopper"),
            ("gift", "Gift"), ("tv", "Tv"), ("paintbrush", "Brush"), ("scissors", "Scissors"), ("binoculars", "Binoculars"),
            ("book.pages", "BookOpenText"),
        ]),
        Category(title: "Health and People", pairings: [
            ("stethoscope", "Stethoscope"), ("pills", "Pill"), ("syringe", "Syringe"), ("waveform.path.ecg", "Activity"),
            ("cross", "Cross"), ("bandage", "Bandage"), ("accessibility", "Accessibility"), ("face.smiling", "Smile"),
            ("hand.raised", "Hand"), ("person.crop.rectangle", "Contact"), ("eye", "Eye"), ("eyeglasses", "Glasses"), ("tshirt", "Shirt"),
            ("crown", "Crown"), ("hand.thumbsup", "ThumbsUp"), ("hand.thumbsdown", "ThumbsDown"),
        ]),
        Category(title: "Animals", pairings: [
            ("dog", "Dog"), ("cat", "Cat"), ("bird", "Bird"), ("fish", "Fish"), ("hare", "Rabbit"), ("tortoise", "Turtle"),
            ("ladybug", "Bug"), ("pawprint", "PawPrint"),
        ]),
        Category(title: "Objects", pairings: [
            ("key", "Key"), ("lock", "Lock"), ("bell", "Bell"), ("phone", "Phone"), ("iphone", "Smartphone"), ("laptopcomputer", "Laptop"),
            ("desktopcomputer", "Monitor"), ("ipad", "Tablet"), ("printer", "Printer"), ("wifi", "Wifi"), ("battery.100", "BatteryFull"),
            ("powerplug", "Plug"), ("wrench.adjustable", "Wrench"), ("hammer", "Hammer"), ("shippingbox", "Package"),
            ("archivebox", "Archive"), ("trash", "Trash2"), ("bag", "ShoppingBag"), ("creditcard", "CreditCard"),
            ("wallet.bifold", "Wallet"), ("banknote", "Banknote"), ("newspaper", "Newspaper"), ("paperclip", "Paperclip"),
            ("link", "Link"), ("hourglass", "Hourglass"), ("alarm", "AlarmClock"), ("applewatch", "Watch"), ("timer", "Timer"),
            ("shield", "Shield"), ("tray", "Inbox"), ("paperplane", "Send"), ("receipt", "Receipt"), ("ruler", "Ruler"),
            ("lamp.table", "Lamp"), ("gear", "Settings"), ("speaker.wave.2", "Volume2"),
        ]),
        Category(title: "Symbols", pairings: [
            ("circle", "Circle"), ("square", "Square"), ("triangle", "Triangle"), ("diamond", "Diamond"), ("hexagon", "Hexagon"),
            ("pentagon", "Pentagon"), ("octagon", "Octagon"), ("checkmark", "Check"), ("xmark", "X"), ("plus", "Plus"),
            ("info.circle", "Info"), ("exclamationmark.circle", "CircleAlert"), ("nosign", "Ban"), ("infinity", "Infinity"),
            ("number", "Hash"), ("at", "AtSign"), ("asterisk", "Asterisk"), ("rosette", "Award"), ("checkmark.seal", "BadgeCheck"),
            ("arrow.right", "ArrowRight"), ("arrow.3.trianglepath", "Recycle"), ("repeat", "Repeat"), ("scope", "Crosshair"),
        ]),
    ]

    /// Every symbol, in the picker's order.
    public static let pairings: [Pairing] = categories.flatMap(\.pairings)

    private static let systemNamesByIconizeName: [String: String] = Dictionary(
        pairings.map { pairing in (pairing.iconizeName, pairing.systemName) }, uniquingKeysWith: { first, _ in first })

    private static let iconizeNamesBySystemName: [String: String] = Dictionary(
        pairings.map { pairing in (pairing.systemName, pairing.iconizeName) }, uniquingKeysWith: { first, _ in first })

    private static let systemNamesByLucideIdentifier: [String: String] = Dictionary(
        pairings.map { pairing in (pairing.lucideIdentifier, pairing.systemName) }, uniquingKeysWith: { first, _ in first })

    private static let lucideIdentifiersBySystemName: [String: String] = Dictionary(
        pairings.map { pairing in (pairing.systemName, pairing.lucideIdentifier) }, uniquingKeysWith: { first, _ in first })

    /// The SF Symbol for Iconize's name of a Lucide icon (`LiBookOpen`), or nil when the name is not one of the pairings.
    public static func systemName(forIconizeName iconizeName: String) -> String? {
        systemNamesByIconizeName[iconizeName]
    }

    /// Iconize's name of the Lucide icon paired with an SF Symbol, or nil when the symbol has no pairing.
    public static func iconizeName(forSystemName systemName: String) -> String? {
        iconizeNamesBySystemName[systemName]
    }

    /// The SF Symbol for Lucide's own name of an icon (`book-open`), or nil when the name is not one of the pairings.
    public static func systemName(forLucideIdentifier lucideIdentifier: String) -> String? {
        systemNamesByLucideIdentifier[lucideIdentifier]
    }

    /// Lucide's own name of the icon paired with an SF Symbol (`map-pin`), or nil when the symbol has no pairing.
    public static func lucideIdentifier(forSystemName systemName: String) -> String? {
        lucideIdentifiersBySystemName[systemName]
    }
}
