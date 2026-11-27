import CCCore
import PhotosUI
import SwiftUI

struct VehicleView: View {
    @Bindable var model: AppModel
    @State private var pick: PhotosPickerItem?
    @State private var loadingPhoto = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack { Spacer(); NetworkBadge(bytesSent: 0, cloudCalls: 0); Spacer() }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Counter Check").font(.system(size: 34, weight: .bold))
                    Text("Check a dealer's service sheet against the factory schedule for your car and mileage.")
                        .font(.system(size: 16)).foregroundStyle(Theme.inkSub)
                }
                Rule()
                vehiclePicker
                cardBox
                if let e = model.error {
                    Text(e).font(.system(size: 14)).foregroundStyle(Theme.tint(.unknown).ink).accessibilityIdentifier("vehicle.error")
                }
                actions
                Text("The photo is read on this iPhone. Names, VIN and the repair order number never leave it.")
                    .font(.system(size: 13)).foregroundStyle(Theme.inkSubSub)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            loadingPhoto = true
            Task {
                defer { loadingPhoto = false; pick = nil }
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    await model.check(image: img, name: "Your sheet")
                } else {
                    model.error = "Could not open that photo."
                }
            }
        }
    }

    private var vehiclePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Your car").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkSubSub)
            Menu {
                ForEach(Vehicle.catalog) { v in
                    Button("\(v.title) · \(SheetScreen.miles(v.mileage)) miles") {
                        model.vehicle = v
                        Task { await model.loadCard() }
                    }
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.vehicle.title).font(.system(size: 20, weight: .semibold))
                        Text("\(SheetScreen.miles(model.vehicle.mileage))-mile service").font(.system(size: 15)).foregroundStyle(Theme.inkSub)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(Theme.inkSubSub)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
            }
            .accessibilityIdentifier("vehicle.menu")
            Text("Cars with a schedule card checked against the factory guide.")
                .font(.system(size: 12)).foregroundStyle(Theme.inkSubSub)
        }
    }

    @ViewBuilder private var cardBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch model.cardLoad {
            case .idle, .loading:
                HStack(spacing: 8) { ProgressView(); Text("Reading the factory schedule card…").foregroundStyle(Theme.inkSub) }
                    .accessibilityIdentifier("card.loading")
            case .missing:
                Text("No checked schedule card for this car and mileage yet.").foregroundStyle(Theme.tint(.unknown).ink)
            case .failed(let why):
                Text(why).foregroundStyle(Theme.tint(.unknown).ink)
                Button("Try again") { Task { await model.loadCard() } }
            case .ready(let c, let origin):
                HStack(alignment: .firstTextBaseline) {
                    Text("Factory schedule · due at \(SheetScreen.miles(c.card.mileage)) miles").font(.system(size: 15, weight: .semibold))
                    Spacer()
                }
                ForEach(Array(c.card.items.enumerated()), id: \.offset) { _, it in
                    HStack(alignment: .firstTextBaseline) {
                        Circle().fill(Theme.tint(.onSchedule).swatch).frame(width: 7, height: 7)
                        Text(it.name).font(.system(size: 15))
                        Spacer()
                        if let p = it.page { Text("p. \(p)").font(.system(size: 13)).foregroundStyle(Theme.inkSubSub) }
                    }
                }
                Text(c.verified ? "Checked by a person against the factory guide · from \(origin.text)"
                     : UIText.cardUnverified)
                    .font(.system(size: 12)).foregroundStyle(Theme.inkSubSub)
                    .accessibilityIdentifier("card.ready")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.rule, lineWidth: 1))
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhotosPicker(selection: $pick, matching: .images) {
                HStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle").accessibilityHidden(true)
                    Text("Choose a photo of the sheet")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle(tint: Theme.tint(.onSchedule).ink))
            .disabled(model.card == nil || loadingPhoto)
            .accessibilityIdentifier("vehicle.pickPhoto")
            Button {
                guard let img = SampleSheet.image(for: model.vehicle) else { return }
                Task { await model.check(image: img, name: "Sample sheet") }
            } label: {
                Text("Try the sample sheet").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle(tint: Theme.inkSub))
            .disabled(model.card == nil || SampleSheet.image(for: model.vehicle) == nil)
            .accessibilityIdentifier("vehicle.sample")
        }
    }
}

/// A synthetic sheet shipped with the app (rendered for the core measurement; no real dealer, customer or VIN).
enum SampleSheet {
    static func image(for v: Vehicle) -> UIImage? {
        guard let url = Bundle.main.url(forResource: "sample-sheet-\(v.key)", withExtension: "jpg"),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}
