import Foundation
import GraphiteCore

/// Which core plugins are on, on this device: each plugin's default, changed by what the
/// person turned off or on in Settings › Core Plugins.
struct CorePluginSwitches: Equatable {
    /// Plugins on by default that the person turned off (`GraphiteDisabledCorePlugins`).
    private(set) var turnedOff: Set<CorePlugin>
    /// Plugins off by default that the person turned on (`GraphiteEnabledCorePlugins`).
    private(set) var turnedOn: Set<CorePlugin>

    static let turnedOffKey = "GraphiteDisabledCorePlugins"
    static let turnedOnKey = "GraphiteEnabledCorePlugins"

    init(turnedOff: Set<CorePlugin>, turnedOn: Set<CorePlugin>) {
        self.turnedOff = turnedOff
        self.turnedOn = turnedOn
    }

    /// The switches as kept in `defaults`; an absent or unreadable list reads as empty.
    init(storedIn defaults: UserDefaults) {
        turnedOff = Self.plugins(storedUnder: Self.turnedOffKey, in: defaults)
        turnedOn = Self.plugins(storedUnder: Self.turnedOnKey, in: defaults)
    }

    func isEnabled(_ plugin: CorePlugin) -> Bool {
        plugin.isEnabledByDefault ? !turnedOff.contains(plugin) : turnedOn.contains(plugin)
    }

    /// Records the choice in the one set that applies to the plugin's default, and drops it
    /// from the other, so a plugin whose default changed keeps only the current answer.
    mutating func setEnabled(_ plugin: CorePlugin, _ isEnabled: Bool) {
        if plugin.isEnabledByDefault {
            turnedOn.remove(plugin)
            if isEnabled { turnedOff.remove(plugin) } else { turnedOff.insert(plugin) }
        } else {
            turnedOff.remove(plugin)
            if isEnabled { turnedOn.insert(plugin) } else { turnedOn.remove(plugin) }
        }
    }

    /// Writes both sets as sorted raw values, the encoding `GraphiteDisabledCorePlugins` has
    /// always had (`ST-04`). The PostgreSQL Mirror's name stays in the list of plugins turned on: it is no core plugin any
    /// more, and Settings tells a device that lists it where it went.
    func store(in defaults: UserDefaults) {
        let formerNames = FormerPostgreSQLMirror.wasTurnedOn(accordingTo: defaults) ? [FormerPostgreSQLMirror.pluginName] : []
        defaults.set(turnedOff.map(\.rawValue).sorted(), forKey: Self.turnedOffKey)
        defaults.set((turnedOn.map(\.rawValue) + formerNames).sorted(), forKey: Self.turnedOnKey)
    }

    private static func plugins(storedUnder key: String, in defaults: UserDefaults) -> Set<CorePlugin> {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(CorePlugin.init(rawValue:)))
    }
}
