// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Enclave",
    platforms: [.macOS(.v14)],
    products: [
        // Core SDK — shared types and protocols used by every target
        .library(name: "EnclaveSDK", targets: ["EnclaveSDK"]),

        // Sensor plugins  (Sources/Sensors/<Name>/)
        .library(name: "WiFiSensor",               targets: ["WiFiSensor"]),
        .library(name: "FilePresenceSensor",        targets: ["FilePresenceSensor"]),
        .library(name: "PowerSensor",               targets: ["PowerSensor"]),
        .library(name: "MonitorSensor",             targets: ["MonitorSensor"]),
        .library(name: "ActiveApplicationSensor",   targets: ["ActiveApplicationSensor"]),
        .library(name: "RunningApplicationSensor",  targets: ["RunningApplicationSensor"]),
        .library(name: "MountedVolumeSensor",       targets: ["MountedVolumeSensor"]),
        .library(name: "ScreenLockSensor",          targets: ["ScreenLockSensor"]),
        .library(name: "USBSensor",                 targets: ["USBSensor"]),
        .library(name: "BluetoothSensor",           targets: ["BluetoothSensor"]),
        .library(name: "NetworkLinkSensor",         targets: ["NetworkLinkSensor"]),
        .library(name: "IPAddressSensor",           targets: ["IPAddressSensor"]),
        .library(name: "DNSSensor",                 targets: ["DNSSensor"]),
        .library(name: "AudioOutputSensor",         targets: ["AudioOutputSensor"]),
        .library(name: "LocationSensor",            targets: ["LocationSensor"]),
        .library(name: "LaptopLidSensor",           targets: ["LaptopLidSensor"]),
        .library(name: "TimeOfDaySensor",           targets: ["TimeOfDaySensor"]),
        .library(name: "HostAvailabilitySensor",    targets: ["HostAvailabilitySensor"]),
        .library(name: "CameraSensor",              targets: ["CameraSensor"]),
        .library(name: "MicrophoneSensor",          targets: ["MicrophoneSensor"]),
        .library(name: "PersistenceSensor",         targets: ["PersistenceSensor"]),
        .library(name: "NetworkPostureSensor",      targets: ["NetworkPostureSensor"]),
        .library(name: "RemoteSessionSensor",       targets: ["RemoteSessionSensor"]),
        .library(name: "ArpWatchSensor",            targets: ["ArpWatchSensor"]),
        .library(name: "IdleSensor",                targets: ["IdleSensor"]),

        // Evaluator plugins  (Sources/Evaluators/<Name>/)
        .library(name: "BuiltinEvaluator", targets: ["BuiltinEvaluator"]),

        // Action plugins  (Sources/Actions/<Name>/)
        .library(name: "ShortcutAction",          targets: ["ShortcutAction"]),
        .library(name: "ShellScriptAction",        targets: ["ShellScriptAction"]),
        .library(name: "OpenAction",               targets: ["OpenAction"]),
        .library(name: "OpenURLAction",            targets: ["OpenURLAction"]),
        .library(name: "OpenAndHideAction",        targets: ["OpenAndHideAction"]),
        .library(name: "QuitApplicationAction",    targets: ["QuitApplicationAction"]),
        .library(name: "SpeakAction",              targets: ["SpeakAction"]),
        .library(name: "MountVolumeAction",        targets: ["MountVolumeAction"]),
        .library(name: "UnmountVolumeAction",      targets: ["UnmountVolumeAction"]),
        .library(name: "DesktopBackgroundAction",  targets: ["DesktopBackgroundAction"]),
        .library(name: "ToggleWiFiAction",         targets: ["ToggleWiFiAction"]),
        .library(name: "TimeMachineAction",        targets: ["TimeMachineAction"]),
        .library(name: "SleepPreventionAction",    targets: ["SleepPreventionAction"]),
        .library(name: "ScreenSaverStartAction",   targets: ["ScreenSaverStartAction"]),
        .library(name: "LockKeychainAction",       targets: ["LockKeychainAction"]),
        .library(name: "NetworkLocationAction",    targets: ["NetworkLocationAction"]),
        .library(name: "DefaultPrinterAction",     targets: ["DefaultPrinterAction"]),
        .library(name: "OnePasswordLockAction",    targets: ["OnePasswordLockAction"]),
        .library(name: "NotifyActionPlugin",       targets: ["NotifyActionPlugin"]),

        // Executables
        .executable(name: "Enclave",     targets: ["EnclaveApp"]),
        .executable(name: "enclavectl",  targets: ["enclavectl"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.3.0"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "6.0.0"),
    ],
    targets: [

        // MARK: - Core SDK

        .target(
            name: "EnclaveSDK",
            path: "Sources/EnclaveSDK",
            linkerSettings: [
                .linkedFramework("SystemConfiguration"),
            ]
        ),

        // MARK: - Sensor plugins

        .target(
            name: "WiFiSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/WiFi",
            linkerSettings: [
                .linkedFramework("CoreWLAN"),
            ]
        ),
        .target(
            name: "FilePresenceSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/FilePresence"
        ),
        .target(
            name: "PowerSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/Power",
            linkerSettings: [
                .linkedFramework("IOKit"),
            ]
        ),
        .target(
            name: "MonitorSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/Monitor",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
        .target(
            name: "ActiveApplicationSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/ActiveApplication",
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
        .target(
            name: "RunningApplicationSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/RunningApplication",
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
        .target(
            name: "MountedVolumeSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/MountedVolume",
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
        .target(
            name: "ScreenLockSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/ScreenLock"
        ),
        .target(
            name: "USBSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/USB",
            linkerSettings: [
                .linkedFramework("IOKit"),
            ]
        ),
        .target(
            name: "BluetoothSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/Bluetooth",
            linkerSettings: [
                .linkedFramework("IOBluetooth"),
            ]
        ),
        .target(
            name: "NetworkLinkSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/NetworkLink",
            linkerSettings: [
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        .target(
            name: "IPAddressSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/IPAddress",
            linkerSettings: [
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        .target(
            name: "DNSSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/DNS",
            linkerSettings: [
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        .target(
            name: "AudioOutputSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/AudioOutput",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
            ]
        ),
        .target(
            name: "LocationSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/Location",
            linkerSettings: [
                .linkedFramework("CoreLocation"),
            ]
        ),
        .target(
            name: "LaptopLidSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/LaptopLid",
            linkerSettings: [
                .linkedFramework("IOKit"),
            ]
        ),
        .target(
            name: "TimeOfDaySensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/TimeOfDay"
        ),
        .target(
            name: "HostAvailabilitySensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/HostAvailability"
        ),
        .target(
            name: "CameraSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/Camera",
            linkerSettings: [
                .linkedFramework("CoreMediaIO"),
            ]
        ),
        .target(
            name: "MicrophoneSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/Microphone",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
            ]
        ),
        .target(
            name: "PersistenceSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/Persistence"
        ),
        .target(
            name: "NetworkPostureSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/NetworkPosture",
            linkerSettings: [
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        .target(
            name: "RemoteSessionSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/RemoteSession",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
            ]
        ),
        .target(
            name: "ArpWatchSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/ArpWatch",
            linkerSettings: [
                .linkedFramework("CoreLocation"),
                .linkedFramework("CoreWLAN"),
            ]
        ),
        .target(
            name: "IdleSensor",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Sensors/Idle",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
            ]
        ),

        // MARK: - Evaluator plugins

        .target(
            name: "BuiltinEvaluator",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Evaluators/Default"
        ),

        // MARK: - Action plugins

        .target(
            name: "ShortcutAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/Shortcut"
        ),
        .target(
            name: "ShellScriptAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/ShellScript"
        ),
        .target(
            name: "OpenAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/Open"
        ),
        .target(
            name: "OpenURLAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/OpenURL"
        ),
        .target(
            name: "OpenAndHideAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/OpenAndHide"
        ),
        .target(
            name: "QuitApplicationAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/QuitApplication"
        ),
        .target(
            name: "SpeakAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/Speak"
        ),
        .target(
            name: "MountVolumeAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/MountVolume"
        ),
        .target(
            name: "UnmountVolumeAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/UnmountVolume"
        ),
        .target(
            name: "DesktopBackgroundAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/DesktopBackground"
        ),
        .target(
            name: "ToggleWiFiAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/ToggleWiFi",
            linkerSettings: [
                .linkedFramework("CoreWLAN"),
            ]
        ),
        .target(
            name: "TimeMachineAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/TimeMachine"
        ),
        .target(
            name: "SleepPreventionAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/SleepPrevention",
            linkerSettings: [
                .linkedFramework("IOKit"),
            ]
        ),
        .target(
            name: "ScreenSaverStartAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/ScreenSaverStart"
        ),
        .target(
            name: "LockKeychainAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/LockKeychain"
        ),
        .target(
            name: "NetworkLocationAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/NetworkLocation"
        ),
        .target(
            name: "DefaultPrinterAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/DefaultPrinter"
        ),
        .target(
            name: "OnePasswordLockAction",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/OnePasswordLock"
        ),
        .target(
            name: "NotifyActionPlugin",
            dependencies: ["EnclaveSDK"],
            path: "Sources/Actions/Notify",
            linkerSettings: [
                .linkedFramework("UserNotifications"),
            ]
        ),

        // MARK: - Main app

        .executableTarget(
            name: "EnclaveApp",
            dependencies: [
                "EnclaveSDK",
                "WiFiSensor",
                "FilePresenceSensor",
                "PowerSensor",
                "MonitorSensor",
                "ActiveApplicationSensor",
                "RunningApplicationSensor",
                "MountedVolumeSensor",
                "ScreenLockSensor",
                "USBSensor",
                "BluetoothSensor",
                "NetworkLinkSensor",
                "IPAddressSensor",
                "DNSSensor",
                "AudioOutputSensor",
                "LocationSensor",
                "LaptopLidSensor",
                "TimeOfDaySensor",
                "HostAvailabilitySensor",
                "CameraSensor",
                "MicrophoneSensor",
                "PersistenceSensor",
                "NetworkPostureSensor",
                "RemoteSessionSensor",
                "ArpWatchSensor",
                "IdleSensor",
                "BuiltinEvaluator",
                "ShortcutAction",
                "ShellScriptAction",
                "OpenAction",
                "OpenURLAction",
                "OpenAndHideAction",
                "QuitApplicationAction",
                "SpeakAction",
                "MountVolumeAction",
                "UnmountVolumeAction",
                "DesktopBackgroundAction",
                "ToggleWiFiAction",
                "TimeMachineAction",
                "SleepPreventionAction",
                "ScreenSaverStartAction",
                "LockKeychainAction",
                "NetworkLocationAction",
                "DefaultPrinterAction",
                "OnePasswordLockAction",
                "NotifyActionPlugin",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            path: "Sources/EnclaveApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ServiceManagement"),
            ]
        ),

        // MARK: - CLI tool

        .executableTarget(
            name: "enclavectl",
            dependencies: [
                "EnclaveSDK",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Sources/enclavectl"
        ),

        // MARK: - Tests

        .testTarget(
            name: "EnclaveTests",
            dependencies: [
                "EnclaveSDK",
                "BuiltinEvaluator",
            ],
            path: "Tests/EnclaveTests"
        ),
    ]
)
