module PanamHappyEnding

// The director of her everyday talk. It decides which pool of her recorded lines fits the moment,
// so a quiet stretch with her sounds like the place and the hour instead of the same few lines.
// The pools are hand-picked lines that stand on their own outside their quests (selection.json,
// categories starting with "dir_"). Nothing here depends on chance: the pools take turns.
//
// - Where: the Aldecaldo camp (within 80 m of the camp marker), the Badlands (the game's own
//   district record), or the city.
// - Weather: rain, from the game's weather system.
// - Time: late at night she is tired.
// Her gifts are in here as well: now and then she hands V nomad food or a drink from her own
// supplies, with a line before and after.
public abstract class PHEDirector {
  public static func PlaceCity() -> Int32 { return 0; }
  public static func PlaceBadlands() -> Int32 { return 1; }
  public static func PlaceCamp() -> Int32 { return 2; }
  public static func PlaceHome() -> Int32 { return 3; }

  public static func Place(player: ref<PlayerPuppet>) -> Int32 {
    if PHEActivities.AtHome(player) { return PHEDirector.PlaceHome(); }
    if Vector4.Distance(player.GetWorldPosition(), PHETowerArrival.MarkerPosition()) <= 80.0 {
      return PHEDirector.PlaceCamp();
    }
    let prevention: ref<PreventionSystem> = player.GetPreventionSystem();
    let district: ref<District> = IsDefined(prevention) ? prevention.GetCurrentDistrict() : null;
    if IsDefined(district) && district.IsBadlands() {
      return PHEDirector.PlaceBadlands();
    }
    return PHEDirector.PlaceCity();
  }

  public static func PlaceName(place: Int32) -> String {
    switch place {
      case 1: return "the Badlands";
      case 2: return "the camp";
      case 3: return "home";
      default: return "the city";
    }
  }

  public static func Raining(game: GameInstance) -> Bool {
    return NotEquals(GameInstance.GetWeatherSystem(game).GetRainIntensityType(), worldRainIntensity.NoRain);
  }

  // The pool for the next quiet line. The four turns go: her quiet lines, the place, the moment
  // (rain, a late night or teasing), and then her married lines once married (her quiet lines
  // before that).
  public static func QuietCategory(turn: Int32, married: Bool, place: Int32, raining: Bool, hour: Int32) -> CName {
    switch turn % 4 {
      case 1:
        if place == PHEDirector.PlaceHome() { return married ? n"married" : n"quiet_moment"; }
        if place == PHEDirector.PlaceCamp() {
          return n"dir_camp";
        }
        return place == PHEDirector.PlaceBadlands() ? n"dir_badlands" : n"dir_city";
      case 2:
        if place == PHEDirector.PlaceHome() { return n"quiet_moment"; }
        if raining {
          return n"quiet_moment";
        }
        return hour >= 23 || hour < 4 ? n"dir_tired" : n"dir_tease";
      case 3:
        return married ? n"married" : n"quiet_moment";
      default:
        return n"quiet_moment";
    }
  }

  public static func TracksAmbientTopic(category: CName) -> Bool {
    return Equals(category, n"morning") || Equals(category, n"night")
      || Equals(category, n"drive_start") || Equals(category, n"drive_together")
      || Equals(category, n"quiet_moment") || Equals(category, n"married")
      || Equals(category, n"dir_camp") || Equals(category, n"dir_city")
      || Equals(category, n"dir_badlands") || Equals(category, n"dir_tired")
      || Equals(category, n"dir_tease") || Equals(category, n"dir_nudge");
  }

  public static func AmbientTopic(source: CName, line: String) -> CName {
    switch source {
      case n"dir_city": return n"night_city_promises";
      case n"dir_tired": return n"tired";
      case n"dir_nudge": return n"get_moving";
      case n"drive_start": return n"start_drive";
    }
    // The camp and shared ride pools contain two recordings of the same line.
    if Equals(line, "1913074409953632256") || Equals(line, "4136124817464418304") {
      return n"could_not_ask_for_more";
    }
    return StringToName(line);
  }

  // Her gifts in turn: her own food first, then the clan's food, drinks and liquor.
  public static func GiftItem(index: Int32) -> TweakDBID {
    switch index % 7 {
      case 1: return t"Items.NomadsDrink1";
      case 2: return t"Items.NomadsFood1";
      case 3: return t"Items.NomadsAlcohol1";
      case 4: return t"Items.NomadsFood2";
      case 5: return t"Items.NomadsDrink2";
      case 6: return t"Items.NomadsAlcohol2";
      default: return t"Items.PanamFood1";
    }
  }

  // The line after a gift: a remark about the food, or a toast.
  public static func GiftLine(index: Int32) -> CName {
    let slot: Int32 = index % 7;
    return slot == 0 || slot == 2 || slot == 4 ? n"gift_food" : n"gift_drink";
  }

  public static func Give(game: GameInstance, player: ref<PlayerPuppet>, item: TweakDBID) -> Bool {
    return GameInstance.GetTransactionSystem(game).GiveItem(player, ItemID.FromTDBID(item), 1);
  }
}
