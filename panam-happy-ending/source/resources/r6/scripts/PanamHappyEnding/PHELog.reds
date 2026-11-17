module PanamHappyEnding

// One log for the whole mod. Every line goes through PHELogSink.Write, which the CET helper
// observes and appends to bin\x64\plugins\cyber_engine_tweaks\mods\PanamHappyEnding\PanamHappyEnding.log.
// Lines written before the CET helper is ready are kept in a small backlog that the helper
// collects once with TakeBacklog, so start-up messages are not lost.
public class PHELogSink extends ScriptableSystem {
  private let m_ready: Bool;
  private let m_backlog: array<String>;

  public final static func Get(game: GameInstance) -> ref<PHELogSink> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHELogSink") as PHELogSink;
  }

  // Observed by the CET helper. The body only keeps the backlog until the helper is ready.
  public func Write(line: String) -> Void {
    if !this.m_ready {
      ArrayPush(this.m_backlog, line);
      if ArraySize(this.m_backlog) > 200 {
        ArrayErase(this.m_backlog, 0);
      }
    }
  }

  public func IsReady() -> Bool {
    return this.m_ready;
  }

  // Called once by the CET helper after it has started observing Write.
  public func TakeBacklog() -> array<String> {
    let lines: array<String> = this.m_backlog;
    ArrayClear(this.m_backlog);
    this.m_ready = true;
    return lines;
  }
}

public abstract class PHELog {
  public static func Info(game: GameInstance, area: String, text: String) -> Void {
    PHELog.Emit(game, "[PHE][" + area + "] " + text);
  }

  public static func Warn(game: GameInstance, area: String, text: String) -> Void {
    PHELog.Emit(game, "[PHE][" + area + "][WARN] " + text);
  }

  // Decision traces (why a line was not spoken). Only written when verbose logging is on.
  public static func Trace(game: GameInstance, area: String, text: String) -> Void {
    if PHEConfig.Get(game).verboseLog {
      PHELog.Emit(game, "[PHE][" + area + "][trace] " + text);
    }
  }

  private static func Emit(game: GameInstance, line: String) -> Void {
    let sink: ref<PHELogSink> = PHELogSink.Get(game);
    if IsDefined(sink) {
      sink.Write(line);
    }
    if PHEConfig.Get(game).debugNotifications {
      PHEDeps.Notify(game, line, true);
    }
  }
}
