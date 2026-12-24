import Foundation

@main
struct CastingTests {
    static func main() {
        var settings = Delivery()
        let old = settings.resolved("A 65-year-old British man sitting beside a fireplace, speaking slowly with a deep, tired voice.")
        precondition(old.gender == "Male" && old.region == "British" && old.age == "Older adult")
        precondition(old.rate < 1 && old.cents < -80 && old.mood == "Tired")
        let young = settings.resolved("An excited woman in her twenties")
        precondition(young.file == "p003_amazement.wav" && young.age == "Young adult")
        settings.gender = "Male"
        settings.emotion = "Calm"
        settings.automaticPitch = false
        settings.pitch = 72
        let fixed = settings.resolved("A sad woman")
        precondition(fixed.file == "p031_serenity.wav" && fixed.cents == 72)
        precondition(fittedRate(1, samples: 12000, available: 10000, enabled: true) == 1.2)
        precondition(fittedRate(1, samples: 24000, available: 10000, enabled: true) == 1.32)
        precondition(fittedRate(1, samples: 12000, available: 10000, enabled: false) == 1)
        print("Casting, overrides and duration checks passed")
    }
}
