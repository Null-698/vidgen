import SwiftUI

struct VoiceControls: View {
    @Binding var settings: Delivery
    let prompt: String
    var body: some View {
        let cast = settings.resolved(prompt)
        VStack(alignment: .leading, spacing: 10) {
            Label("Pocket TTS", systemImage: "person.wave.2").font(.headline)
            Text(cast.title).font(.subheadline)
            Text(String(format: "%.2f× pace · %+.2f semitones", cast.rate, Double(cast.cents)/100))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            DisclosureGroup("Voice direction") {
                choice("Gender", $settings.gender, ["Female","Male"])
                choice("Age", $settings.age, ["Young adult","Middle-aged","Older adult"])
                choice("Accent", $settings.accent, ["Expressive","American","British"])
                choice("Emotion", $settings.emotion, Delivery.moods)
                Text(cast.region == "Expressive" ? "Uses EARS emotion recordings. Age is approximated with pace and pitch." : "Accent takes priority. Emotion shapes pace, pitch and variation on a fixed voice.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Automatic pace", isOn: $settings.automaticPace)
                if !settings.automaticPace { Slider(value: $settings.speed, in: 0.75...1.3, step: 0.05) }
                Toggle("Automatic pitch", isOn: $settings.automaticPitch)
                if !settings.automaticPitch { Slider(value: $settings.pitch, in: -250...250, step: 10) }
                Toggle("Fit dialogue to video", isOn: $settings.fit)
                Text("Fitting can increase speed up to 1.32×. Longer lines need more time or fewer words.").font(.caption)
                Button("Reset to automatic") { settings = Delivery() }
            }
            Text("English · EARS expressive voices are for noncommercial use.").font(.caption2).foregroundStyle(.secondary)
        }
    }
    private func choice(_ name: String, _ value: Binding<String>, _ options: [String]) -> some View {
        HStack {
            Text(name)
            Spacer()
            Picker(name, selection: value) {
                ForEach(["Auto"] + options, id: \.self) { Text($0).tag($0) }
            }
        }
    }
}
