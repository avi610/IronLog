import Foundation

/// Fixed IDs for lifts used by built-in programs. The seed catalog must use the same IDs.
/// They are written to saved data, so never change one.
public enum BuiltInExerciseID {
    public static let backSquat = id(1)
    public static let benchPress = id(2)
    public static let deadlift = id(3)
    public static let overheadPress = id(4)
    public static let barbellRow = id(5)
    public static let romanianDeadlift = id(6)
    public static let inclineDumbbellPress = id(7)
    public static let latPulldown = id(8)
    public static let seatedCableRow = id(9)
    public static let dumbbellShoulderPress = id(10)
    public static let lateralRaise = id(11)
    public static let dumbbellCurl = id(12)
    public static let tricepsPushdown = id(13)
    public static let legPress = id(14)
    public static let legCurl = id(15)
    public static let legExtension = id(16)
    public static let standingCalfRaise = id(17)
    public static let pullUp = id(18)
    public static let plank = id(19)

    private static func id(_ number: UInt8) -> UUID {
        UUID(uuid: (0x1A, 0x0E, 0x5E, 0x7D, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number))
    }
}
