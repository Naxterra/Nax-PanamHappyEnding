module PanamHappyEnding

// Generated from the native synchronized scene pairs by prepare-affection-scene.py.
// Navigation and scene placement use the same coordinates.
public abstract class PHEAffectionLayout {
  public static func Offset(kind: Int32) -> Vector4 {
    switch kind {
      case 1: return new Vector4(-0.0053710938, 0.5507812500, 0.0083618164, 0.0);
      case 2: return new Vector4(-0.1201054940, 0.9564475746, 0.0267966090, 0.0);
      case 3: return new Vector4(0.1842319631, 1.8356186858, -0.0000047810, 0.0);
      case 4: return new Vector4(0.6934578170, -0.1241892345, -0.0000000000, 0.0);
      case 6: return new Vector4(-0.0053710938, 0.5507812500, 0.0083618164, 0.0);
      default: return Vector4.EmptyVector();
    }
  }
}
