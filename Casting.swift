import Foundation

struct Delivery: Equatable {
    var gender = "Auto"
    var age = "Auto"
    var accent = "Auto"
    var emotion = "Auto"
    var speed = 1.0
    var pitch = 0.0
    var automaticPace = true
    var automaticPitch = true
    var fit = true

    static let moods = ["Neutral", "Calm", "Excited", "Amused", "Angry", "Afraid", "Sad", "Tired", "Nostalgic"]
    static let recordings = ["neutral", "serenity", "amazement", "amusement", "anger", "fear", "sadness", "disappointment", "contentment"]

    func resolved(_ prompt: String) -> Casting {
        let text = prompt.lowercased()
        let words = Set(text.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        func has(_ list: String) -> Bool { list.split(separator: " ").contains { words.contains(String($0)) } }
        let male = has("man male gentleman father uncle grandfather grandpa husband brother boy he his")
        let female = has("woman female lady mother aunt grandmother grandma wife sister girl she her")
        let role = gender == "Auto" ? (male && !female ? "Male" : "Female") : gender
        var band = "Middle-aged"
        if has("young youthful student teen twenties") { band = "Young adult" }
        if has("elderly older senior retired grandma grandpa grandmother grandfather aged") && !text.contains("middle") { band = "Older adult" }
        if let r = text.range(of: #"\b[1-9][0-9](?=s\b|[- ]year|[- ]yr| years| y/o)"#, options: .regularExpression),
           let years = Int(text[r]) {
            band = years < 35 ? "Young adult" : (years < 60 ? "Middle-aged" : "Older adult")
        }
        if age != "Auto" { band = age }
        let british = has("british brit england london uk") || text.contains("english accent")
        var region = british ? "British" : (has("american usa") ? "American" : "Expressive")
        if accent != "Auto" { region = accent }
        var mood = "Neutral"
        let cues = ["calm gently gentle soothing softly peaceful quietly",
                    "excited excitedly ecstatic surprised amazed enthusiastic thrilled",
                    "happy happily cheerful amused laughing playful joyful",
                    "angry angrily furious yelling shouting shouts enraged",
                    "afraid scared terrified nervous fear fearful panicked trembling",
                    "sad sadly crying heartbroken grief grieving tearful",
                    "tired weary sleepy exhausted drowsy",
                    "nostalgic wistful reminiscing remembering"]
        for (i, cue) in cues.enumerated() where has(cue) { mood = Self.moods[i+1]; break }
        if emotion != "Auto" { mood = emotion }
        let idx = Self.moods.firstIndex(of: mood) ?? 0
        let actor = role == "Male" ? "p031" : "p003"
        var reference = actor + "_" + Self.recordings[idx] + ".wav"
        if region == "British" { reference = role == "Male" ? "p226_023.wav" : "p225_023.wav" }
        if region == "American" { reference = role == "Male" ? "p360_023.wav" : "p361_023.wav" }
        var rate = [1.0,0.96,1.09,1.04,1.06,1.07,0.94,0.9,0.94][idx]
        var cents = [0, -14, 60, 36, -10, 53, -28, -38, -18][idx]
        if band == "Older adult" { rate *= 0.94; cents -= 44 }
        if band == "Young adult" { rate *= 1.035; cents += 32 }
        if has("slow slowly deliberate") { rate = 0.86 }
        if has("fast quickly rapidly rushed") { rate = 1.15 }
        if has("deep baritone low") { cents -= 80 }
        if text.contains("high pitched") || text.contains("high-pitched") { cents += 80 }
        return Casting(gender: role, age: band, region: region, mood: mood, file: reference,
                       rate: automaticPace ? rate : speed, cents: automaticPitch ? cents : Int(pitch),
                       temperature: [63,56,75,73,72,71,60,56,62][idx], fit: fit)
    }
}

struct Casting: Equatable {
    let gender, age, region, mood, file: String
    let rate: Double
    let cents, temperature: Int
    let fit: Bool
    var title: String { [gender, age, region, mood].joined(separator: " · ") }
}


func fittedRate(_ requested: Double, samples: Int, available: Int, enabled: Bool) -> Double {
    guard enabled else { return requested }
    return max(requested, min(1.32, Double(samples) / Double(max(1, available))))
}
