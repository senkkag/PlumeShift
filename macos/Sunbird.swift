import Foundation

struct PreferencesEnvelope: Decodable {
  struct Preferences: Decodable {
    let revision: Int
    let switching, voice, pip, pinning, profiles, mirror, snapshot, badge: Bool
  }
  let preferences: Preferences
}

func importPreferences() -> Bool {
  let defaults = UserDefaults.standard
  let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  var homes = ["libdiscord", "discordcanary/phoenix", "discord/phoenix", "discordptb/phoenix"].map {
    base.appendingPathComponent($0 + "/sunbird")
  }
  homes.append(Setup.home)
  let updates = homes.compactMap { home -> PreferencesEnvelope.Preferences? in
    let url = home.appendingPathComponent("storage/plumeshift.json")
    guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 16384,
      let data = try? Data(contentsOf: url)
    else { return nil }
    return try? JSONDecoder().decode(PreferencesEnvelope.self, from: data).preferences
  }
  guard let p = updates.max(by: { $0.revision < $1.revision }),
    p.revision > defaults.integer(forKey: "sunbirdRevision")
  else { return false }
  Feature.switching.set(p.switching)
  Feature.voice.set(p.voice)
  Feature.pip.set(p.pip)
  Feature.pinning.set(p.pinning)
  Feature.profiles.set(p.profiles)
  Feature.mirror.set(p.mirror)
  Feature.snapshot.set(p.snapshot)
  Feature.badge.set(p.badge)
  defaults.set(p.revision, forKey: "sunbirdRevision")
  return true
}
