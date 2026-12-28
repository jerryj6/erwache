import Foundation
import CoreGraphics
import IOKit
import IOKit.hid

// ==============================================================================
// erwache-lid-sentinel
// Smoothly dims display & keyboard backlight via Apple Silicon Lid Angle Sensor
// to true zero (0.0) without disconnecting the display or GPU.
//
// Usage:
//   erwache-lid-sentinel [--open-deg 45] [--closed-deg 5] [--rate 0.12]
// ==============================================================================

@_silgen_name("DisplayServicesGetBrightness")
func DisplayServicesGetBrightness(_ display: CGDirectDisplayID, _ brightness: UnsafeMutablePointer<Float>) -> Int32

@_silgen_name("DisplayServicesSetBrightness")
func DisplayServicesSetBrightness(_ display: CGDirectDisplayID, _ brightness: Float) -> Int32

let mainDisplay = CGMainDisplayID()

// Configurable hinge geometry calibration
var thetaOpen: Double = 45.0
var thetaClosed: Double = 5.0
var glideRate: Float = 0.12

let args = CommandLine.arguments
var argIdx = 1
while argIdx < args.count {
    switch args[argIdx] {
    case "--open-deg":
        if argIdx + 1 < args.count, let v = Double(args[argIdx + 1]), v > 0, v <= 180 {
            thetaOpen = v
            argIdx += 1
        }
    case "--closed-deg":
        if argIdx + 1 < args.count, let v = Double(args[argIdx + 1]), v >= 0, v < 180 {
            thetaClosed = v
            argIdx += 1
        }
    case "--rate":
        if argIdx + 1 < args.count, let v = Float(args[argIdx + 1]), v > 0.01, v <= 1.0 {
            glideRate = v
            argIdx += 1
        }
    case "-h", "--help":
        print("Usage: erwache-lid-sentinel [--open-deg N] [--closed-deg N] [--rate F]")
        exit(0)
    default:
        break
    }
    argIdx += 1
}

if thetaOpen <= thetaClosed {
    thetaOpen = thetaClosed + 1.0
}

// 100 Hz analog interpolation
let frameIntervalUs: useconds_t = 10_000

// CoreBrightness client for DisplayBrightnessFactor & keyboard backlight
var bscClient: AnyObject? = nil
var bscSetMethod: (@convention(c) (AnyObject, Selector, AnyObject, NSString) -> Void)? = nil

var kbdClient: AnyObject? = nil
var kbdGetMethod: (@convention(c) (AnyObject, Selector, UInt64) -> Float)? = nil
var kbdSetMethod: (@convention(c) (AnyObject, Selector, Float, UInt64) -> Void)? = nil
var kbdID: UInt64 = 95158272

if dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil {
    if let bscClass = NSClassFromString("BrightnessSystemClient") as? NSObject.Type {
        let bsc = bscClass.init()
        bscClient = bsc
        let selSet = NSSelectorFromString("setProperty:forKey:")
        let imp = class_getMethodImplementation(bscClass, selSet)
        bscSetMethod = unsafeBitCast(imp, to: (@convention(c) (AnyObject, Selector, AnyObject, NSString) -> Void).self)
    }

    if let kbdClass = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type {
        let client = kbdClass.init()
        kbdClient = client
        if let kbIDs = client.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))?.takeRetainedValue() as? [UInt64], let firstID = kbIDs.first {
            kbdID = firstID
        }
        let selGet = NSSelectorFromString("brightnessForKeyboard:")
        let selSet = NSSelectorFromString("setBrightness:forKeyboard:")
        let getImp = class_getMethodImplementation(kbdClass, selGet)
        let setImp = class_getMethodImplementation(kbdClass, selSet)
        kbdGetMethod = unsafeBitCast(getImp, to: (@convention(c) (AnyObject, Selector, UInt64) -> Float).self)
        kbdSetMethod = unsafeBitCast(setImp, to: (@convention(c) (AnyObject, Selector, Float, UInt64) -> Void).self)
    }
}

func setBacklightFactor(_ factor: Float) {
    guard let client = bscClient, let setM = bscSetMethod else { return }
    setM(client, NSSelectorFromString("setProperty:forKey:"), NSNumber(value: factor), "DisplayBrightnessFactor" as NSString)
}

func getKeyboardBrightness() -> Float {
    guard let client = kbdClient, let getM = kbdGetMethod else { return 0.0 }
    return getM(client, NSSelectorFromString("brightnessForKeyboard:"), kbdID)
}

func setKeyboardBrightness(_ val: Float) {
    guard let client = kbdClient, let setM = kbdSetMethod else { return }
    setM(client, NSSelectorFromString("setBrightness:forKeyboard:"), val, kbdID)
}

// User baselines (defaults to 1.0 / 0.0 if launched with lid closed)
var userBaselineBrightness: Float = 1.0
var userBaselineKeyboard: Float = 0.0

var currentDisplay: Float = 1.0
var currentKeyboard: Float = 0.0
var lastHardwareBrightness: Float = -1.0
var isRunning = true
var isZeroPinned = false

func restoreAndExit() {
    isRunning = false
    setBacklightFactor(1.0)
    _ = DisplayServicesSetBrightness(mainDisplay, userBaselineBrightness)
    setKeyboardBrightness(userBaselineKeyboard)
    exit(0)
}

signal(SIGINT) { _ in restoreAndExit() }
signal(SIGTERM) { _ in restoreAndExit() }
signal(SIGHUP) { _ in restoreAndExit() }

// Locate Apple Silicon Lid Angle Sensor HID device
let noOptions = IOOptionBits(kIOHIDOptionsTypeNone)
let hidManager = IOHIDManagerCreate(kCFAllocatorDefault, noOptions)
IOHIDManagerOpen(hidManager, noOptions)

let matching: [String: Any] = [
    kIOHIDVendorIDKey as String: 0x05AC,
    kIOHIDProductIDKey as String: 0x8104,
    "UsagePage": 0x0020,
    "Usage": 0x008A
]
IOHIDManagerSetDeviceMatching(hidManager, matching as CFDictionary)

var lasDevice: IOHIDDevice?
if let devices = IOHIDManagerCopyDevices(hidManager) as? Set<IOHIDDevice> {
    for dev in devices {
        if let prod = IOHIDDeviceGetProperty(dev, kIOHIDProductKey as CFString) as? String, prod == "las" {
            lasDevice = dev
            break
        }
    }
}

if let dev = lasDevice {
    _ = IOHIDDeviceOpen(dev, noOptions)
}

func readAngle() -> Double? {
    guard let dev = lasDevice else { return nil }
    var report = [UInt8](repeating: 0, count: 8)
    var length = CFIndex(report.count)
    let res = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 1, &report, &length)
    if res == kIOReturnSuccess && length >= 3 {
        let raw = UInt16(report[2]) << 8 | UInt16(report[1])
        if raw > 180 {
            return Double(Int(raw) - 360)
        }
        return Double(raw)
    }
    return nil
}

func getClamshellClosed() -> Bool {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard service != 0 else { return false }
    defer { IOObjectRelease(service) }
    if let prop = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool {
        return prop
    }
    return false
}

// Initial snapshot
let initialClamshell = getClamshellClosed()
let initialAngle = readAngle() ?? 0.0

if !initialClamshell && initialAngle >= thetaClosed {
    var initHW: Float = 1.0
    if DisplayServicesGetBrightness(mainDisplay, &initHW) == 0 && initHW >= 0.05 {
        userBaselineBrightness = initHW
    }
    userBaselineKeyboard = getKeyboardBrightness()
    currentDisplay = userBaselineBrightness
    currentKeyboard = userBaselineKeyboard
} else {
    currentDisplay = 0.0
    currentKeyboard = 0.0
    isZeroPinned = true
}

var smoothedAngle: Double = initialAngle
var isFullyOpenAndSettled = false

while isRunning {
    let rawAngleOpt = readAngle()
    let clamshellClosed = getClamshellClosed()

    var rawAngle: Double
    if let a = rawAngleOpt {
        rawAngle = a
    } else {
        rawAngle = clamshellClosed ? 0.0 : 100.0
    }

    if clamshellClosed && rawAngle > 10.0 {
        rawAngle = 0.0
    }

    smoothedAngle += (rawAngle - smoothedAngle) * 0.20

    let targetFactor: Double
    if smoothedAngle <= thetaClosed || clamshellClosed {
        targetFactor = 0.0
    } else if smoothedAngle >= thetaOpen {
        targetFactor = 1.0
    } else {
        targetFactor = (smoothedAngle - thetaClosed) / (thetaOpen - thetaClosed)
    }

    let targetDisplay = userBaselineBrightness * Float(targetFactor)
    let targetKeyboard = userBaselineKeyboard * Float(targetFactor)

    if smoothedAngle >= thetaOpen && abs(currentDisplay - userBaselineBrightness) < 0.002 {
        if !isFullyOpenAndSettled {
            setBacklightFactor(1.0)
            _ = DisplayServicesSetBrightness(mainDisplay, userBaselineBrightness)
            setKeyboardBrightness(userBaselineKeyboard)
            currentDisplay = userBaselineBrightness
            currentKeyboard = userBaselineKeyboard
            lastHardwareBrightness = userBaselineBrightness
            isFullyOpenAndSettled = true
            isZeroPinned = false
        }

        // Track manual user brightness adjustments (F1/F2) while open
        var currentHW: Float = 1.0
        if DisplayServicesGetBrightness(mainDisplay, &currentHW) == 0 && currentHW >= 0.05 {
            if abs(currentHW - userBaselineBrightness) > 0.005 {
                userBaselineBrightness = currentHW
                currentDisplay = currentHW
                lastHardwareBrightness = currentHW
            }
        }
        let curKbd = getKeyboardBrightness()
        if abs(curKbd - userBaselineKeyboard) > 0.02 {
            userBaselineKeyboard = curKbd
            currentKeyboard = curKbd
        }
    } else {
        isFullyOpenAndSettled = false

        if targetFactor == 0.0 {
            if !isZeroPinned {
                _ = DisplayServicesSetBrightness(mainDisplay, 0.0)
                setBacklightFactor(0.0)
                setKeyboardBrightness(0.0)
                currentDisplay = 0.0
                currentKeyboard = 0.0
                lastHardwareBrightness = 0.0
                isZeroPinned = true
            } else {
                var chk: Float = 0
                if DisplayServicesGetBrightness(mainDisplay, &chk) == 0 && chk > 0.001 {
                    _ = DisplayServicesSetBrightness(mainDisplay, 0.0)
                    setBacklightFactor(0.0)
                }
            }
        } else {
            if isZeroPinned {
                setBacklightFactor(1.0)
                isZeroPinned = false
            }

            let deltaD = targetDisplay - currentDisplay
            if abs(deltaD) > 0.0005 {
                currentDisplay += deltaD * glideRate
                if abs(targetDisplay - currentDisplay) < 0.001 {
                    currentDisplay = targetDisplay
                }

                if abs(currentDisplay - lastHardwareBrightness) >= 0.001 {
                    let clamped = max(0.0, min(1.0, currentDisplay))
                    _ = DisplayServicesSetBrightness(mainDisplay, clamped)
                    lastHardwareBrightness = clamped
                }
            }

            let deltaK = targetKeyboard - currentKeyboard
            if abs(deltaK) > 0.005 {
                currentKeyboard += deltaK * glideRate
                setKeyboardBrightness(max(0.0, min(1.0, currentKeyboard)))
            }
        }
    }

    usleep(frameIntervalUs)
}

if let dev = lasDevice {
    IOHIDDeviceClose(dev, noOptions)
}
IOHIDManagerClose(hidManager, noOptions)
setBacklightFactor(1.0)
_ = DisplayServicesSetBrightness(mainDisplay, userBaselineBrightness)
setKeyboardBrightness(userBaselineKeyboard)
