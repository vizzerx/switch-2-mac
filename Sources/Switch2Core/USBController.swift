import Foundation

/// The controller on USB.
public enum USBController {
    public static let vendorID = 0x057E
    public static let productID = 0x2069
    /// Takes the commands. The other interfaces are HID and audio.
    public static let commandInterface = 1
    /// Report 0x09 without this first byte is what Bluetooth sends.
    public static let reportID: UInt8 = 0x09

    /// Starts the input reports, which make the controller an ordinary gamepad.
    ///
    /// This one command is enough. Longer lists found elsewhere include
    /// 0x15, which replaces the console stored in the controller, and 0x03/0x01,
    /// which wakes the console. Neither may ever be sent from here.
    /// The last six bytes stand for the address of the host and are not stored.
    public static let start: [UInt8] = [
        0x03, 0x91, 0x00, 0x0D, 0x00, 0x08, 0x00, 0x00, 0x01, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
    ]

    /// Asks for report 0x09, the one it sends when new. Another program may have
    /// chosen another, which stays until the controller is unplugged.
    public static let selectReport: [UInt8] = [
        0x03, 0x91, 0x00, 0x0A, 0x00, 0x04, 0x00, 0x00, reportID, 0x00, 0x00, 0x00,
    ]

    /// Tells games built on SDL which button is which, as SDL does not know this
    /// controller. The first line follows the letters, the second the positions;
    /// a game chooses, as with other Nintendo controllers. Version 0 in the ID
    /// stands for any firmware. The "~" turns the vertical axes, which grow upwards.
    public static let sdlMapping: String = {
        let common = "back:b14,start:b6,guide:b16,misc1:b17,leftshoulder:b12,rightshoulder:b4,"
            + "lefttrigger:b13,righttrigger:b5,leftstick:b15,rightstick:b7,"
            + "dpup:b11,dpdown:b8,dpleft:b10,dpright:b9,leftx:a0,lefty:a1~,rightx:a2,righty:a3~,"
            + "paddle1:b18,paddle2:b19,platform:Mac OS X,"
        return [("a:b1,b:b0,x:b3,y:b2,", ""), ("a:b0,b:b1,x:b2,y:b3,", "!")].map { buttons, not in
            "030000007e0500006920000000000000,Nintendo Switch 2 Pro Controller,\(buttons)\(common)"
                + "hint:\(not)SDL_GAMECONTROLLER_USE_BUTTON_LABELS:=1,"
        }.joined(separator: "\n")
    }()
}
