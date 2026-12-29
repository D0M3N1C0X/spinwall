import SwiftUI
import SpinwallKit

/// Under the wall: the centred album, what you wrote about it, how often you played it, and what it is.
struct InfoPanel: View {
    @ObservedObject var model: AppModel
    let album: Album
    let openSettings: () -> Void

    @State private var removing = false
    @State private var keeping = false
    @FocusState private var writing: Bool
    @Environment(\.horizontalSizeClass) private var width

    private var queue: Bool { model.visit == nil && album.shelf == .queue }
    private let faint = Color.white.opacity(0.75)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(album.title).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text(album.artist).font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.88))
                Text([album.year.map(String.init) ?? "", album.genre, album.trackCount > 0 ? plural(album.trackCount, "song") : "", album.lengthText]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(faint)
            }
            if let visit = model.visit { keepBox(visit) }
            if queue { ListenedBox(album: album) { model.markListened(album) } }

            let columns = width == .regular ? AnyLayout(HStackLayout(alignment: .top, spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            columns {
                if model.visit == nil { mine.frame(maxWidth: .infinity, alignment: .leading) }
                about.frame(maxWidth: .infinity, alignment: .leading)
            }

            if model.visit == nil {
                Button(queue ? "Remove from list" : "Remove from wall", role: .destructive) { removing = true }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.52))
                    .frame(minHeight: 44)
                    .confirmationDialog("Remove “\(album.title)” from \(queue ? "your list" : "your wall")? Your notes for it will be deleted.", isPresented: $removing, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) { model.remove(album) }
                    }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { writing = false }.fontWeight(.semibold)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).textCase(.uppercase).kerning(0.4).foregroundStyle(faint).accessibilityAddTraits(.isHeader)
    }

    // MARK: Yours

    private var mine: some View {
        VStack(alignment: .leading, spacing: 8) {
            label(queue ? "Why you want to hear it" : "Your notes")
            if !queue {
                Stars(rating: album.rating) { n in model.update(album) { $0.rating = n } }
                listenedOn
            }
            TextField(queue ? "Who recommended it? What caught your ear?" : "What did it make you feel? Where were you?", text: note, axis: .vertical)
                .lineLimit(3...10)
                .focused($writing)
                .padding(12)
                .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel("Your note")
                .accessibilityIdentifier("note")
        }
    }

    private var note: Binding<String> {
        Binding(get: { album.note }, set: { text in model.update(album) { $0.note = String(text.prefix(20000)) } })
    }

    @ViewBuilder private var listenedOn: some View {
        if let day = Album.date(day: album.listenedOn) {
            DatePicker("Listened on", selection: Binding(get: { day }, set: { new in model.update(album) { $0.listenedOn = Album.day(new) } }),
                       in: ...Date.now.addingTimeInterval(86400), displayedComponents: .date)
                .foregroundStyle(.white.opacity(0.88))
        } else {
            Button("Add the day you listened to it") { model.update(album) { $0.listenedOn = Album.day(.now) } }
                .fontWeight(.semibold).frame(minHeight: 44)
        }
    }

    // MARK: About

    private var about: some View {
        VStack(alignment: .leading, spacing: 8) {
            let stats = model.stats(for: album)
            if model.visit == nil || stats != nil {
                label("Your listening")
                listening(stats).padding(.bottom, 10)
            }
            label("About this album")
            blurb
        }
        .font(.callout)
        .foregroundStyle(.white.opacity(0.88))
    }

    @ViewBuilder private func listening(_ stats: AlbumStats?) -> some View {
        if let s = stats {
            if queue {
                Text("You’ve already played its songs **\(plural(s.plays, "time"))**, last \(relative(s.lastDate)). Time to move it to your wall?")
            } else {
                Text("You’ve played its songs **\(plural(s.plays, "time"))**.")
                if s.topCount > 1 { Text("Most played: \(Text(verbatim: s.topTitle).bold()) (\(plural(s.topCount, "time")))") }
                Text("First played \(shortDay(s.firstDate)) · last played \(relative(s.lastDate))").foregroundStyle(faint)
            }
        } else if queue {
            Text("You haven’t played it yet.").foregroundStyle(faint)
        } else if model.store.history.isEmpty {
            Text("Add your Spotify history to see how often you play it.").foregroundStyle(faint)
            Button("Add history", action: openSettings).fontWeight(.semibold).frame(minHeight: 36)
        } else {
            Text("Not in your listening history yet.").foregroundStyle(faint)
        }
    }

    @ViewBuilder private var blurb: some View {
        if let blurb = album.blurb {
            Text(verbatim: blurb.text)
            Link("Read more on Wikipedia", destination: blurb.url).font(.footnote).underline().frame(minHeight: 36)
        } else if album.blurbTried {
            Text("Wikipedia doesn’t have a page for this album yet.").foregroundStyle(faint)
        } else if model.blurbFailed.contains(album.id) {
            Text("Couldn’t load the description. Check your internet connection.").foregroundStyle(faint)
        } else {
            Text("Looking it up…").foregroundStyle(faint)
        }
    }

    // MARK: On someone else's wall

    private func keepBox(_ visit: Visit) -> some View {
        let here = album.itunesId.flatMap { model.store.album(itunesId: $0) }
        let stars = visit.rating(album)
        let words = [
            stars > 0 ? "\(visit.link.name.isEmpty ? "They" : visit.link.name) gave it \(plural(stars, "star"))" : "",
            here.map { $0.shelf == .wall ? "It’s on your wall too" : "It’s in your To listen" } ?? "",
        ].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 12) {
            Text(words.isEmpty ? "New to you? Keep it for later." : words).font(.subheadline).foregroundStyle(.white.opacity(0.88))
            Button(here != nil ? "Added" : keeping ? "Adding…" : "I want to hear it") {
                guard let id = album.itunesId else { return }
                keeping = true
                Task {
                    let ok = await model.add(id, to: .queue, country: visit.link.country, quiet: true)
                    model.say(ok ? "Added “\(album.title)” to To listen" : "Couldn’t add the album. Check your internet connection.")
                    keeping = false
                }
            }
            .buttonStyle(WhiteCapsule())
            .disabled(here != nil || keeping)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Five stars. Tapping the last one again takes them away. One adjustable control for VoiceOver.
struct Stars: View {
    let rating: Int
    let set: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { n in
                Button { set(rating == n ? 0 : n) } label: {
                    Image(systemName: "star.fill")
                        .font(.system(size: 25))
                        .foregroundStyle(n <= rating ? Color(red: 1, green: 0.84, blue: 0.04) : .white.opacity(0.3))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, -8)
        .sensoryFeedback(.selection, trigger: rating)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your rating")
        .accessibilityValue(rating == 0 ? "No stars" : plural(rating, "star"))
        .accessibilityAdjustableAction { set(min(5, max(0, rating + ($0 == .increment ? 1 : -1)))) }
        .accessibilityIdentifier("stars")
    }
}
