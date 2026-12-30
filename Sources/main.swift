import AppKit

let arguments = CommandLine.arguments
switch arguments.dropFirst().first {
case "--self-test": Dev.selfTest()
case "--icon" where arguments.count > 2: try Dev.icon(to: arguments[2])
case "--sign" where arguments.count > 2: try Updates.sign(arguments[2])
case "--frames" where arguments.count > 2: try Dev.frames(to: arguments[2])
default:
    let delegate = App()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.run()
}
