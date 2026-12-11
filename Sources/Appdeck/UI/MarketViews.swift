import AppdeckKit
import Charts
import SwiftUI

struct VersionChooser: View {
  let item: StoreApp
  @Bindable var model: Model
  @Binding var selection: StoreVersion?
  @Environment(\.dismiss) private var dismiss
  @State private var rows = [StoreVersion]()
  @State private var query = ""
  @State private var loading = true
  @State private var error: String?
  @State private var retry = 0

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      PanelHeading(
        title: L("Choose a version"), icon: "clock.arrow.circlepath", done: { dismiss() })
      Text(item.trackName).font(.headline).foregroundStyle(.secondary)
      TextField(L("Search by version or build ID"), text: $query).textFieldStyle(.roundedBorder)
      List {
        if query.isEmpty { row(nil, label: L("Latest release"), detail: item.version) }
        ForEach(
          rows.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
              || $0.id.contains(query)
          }
        ) { row in
          self.row(row, label: row.title, detail: row.version == nil ? nil : "ID " + row.id)
        }
      }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 12))
      if loading {
        ProgressView().controlSize(.small)
      } else if let error {
        HStack {
          Text(error).font(.callout)
          Button(L("Try Again")) { retry += 1 }
        }
      } else if rows.isEmpty {
        Text(L("No historical builds were listed for this app.")).foregroundStyle(.secondary)
      }
    }.padding(24).frame(minWidth: 420, idealWidth: 500, minHeight: 420, idealHeight: 520)
      .task(id: retry) {
        loading = true
        error = nil
        do { rows = try await model.storeVersions(item) } catch  where !Task.isCancelled {
          self.error = error.localizedDescription
        } catch {}
        loading = false
      }
  }
  private func row(_ value: StoreVersion?, label: String, detail: String?) -> some View {
    Button {
      selection = value
      dismiss()
    } label: {
      HStack {
        Text(label).font(.headline)
        Spacer()
        if let detail { Text(detail).font(.callout.monospacedDigit()).foregroundStyle(.secondary) }
        Image(systemName: "checkmark").opacity(selection?.id == value?.id ? 1 : 0)
      }.padding(.vertical, 4).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

struct PriceSection: View {
  let item: StoreApp
  @Bindable var model: Model
  @State private var comparing = false
  @State private var current: StoreApp?
  @Environment(\.locale) private var locale

  var body: some View {
    let observations = model.library.prices[item.id, default: []].filter {
      $0.region == model.country
    }
    let currency = current?.currency ?? observations.last?.currency
    let prices = observations.filter { $0.currency == currency }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        SectionTitle(title: L("Price history"))
        Button(L("Compare regions"), systemImage: "globe") { comparing = true }.fixedSize()
      }
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(current?.price == 0 ? L("Free") : current?.formattedPrice ?? "—").font(.title.bold())
        Text([model.country.uppercased(), currency].compactMap { $0 }.joined(separator: " · "))
          .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
      }
      if let first = prices.first {
        if prices.count > 1 {
          Chart(prices) { entry in
            LineMark(x: .value(L("Date"), entry.date), y: .value(L("Price"), entry.amount))
              .interpolationMethod(.stepEnd)
            PointMark(x: .value(L("Date"), entry.date), y: .value(L("Price"), entry.amount))
          }.frame(height: 124).accessibilityLabel(L("Observed Store prices"))
        }
        Text(
          L("Observed on this Mac since") + " "
            + first.date.formatted(.dateTime.day().month(.wide).year().locale(locale))
        )
        .font(.callout).foregroundStyle(.secondary)
      }
    }.task(id: [String(item.id), model.country, model.language]) {
      current = nil
      let region = model.country
      guard
        let app = try? await Catalog.lookup(
          ids: [item.id], country: region, language: InterfaceLanguage.current
        ).first,
        !Task.isCancelled, region == model.country
      else { return }
      current = app
      model.observe([app], region: region)
    }.sheet(isPresented: $comparing) { RegionPrices(item: item, model: model) }
  }
}

private struct RegionPrices: View {
  let item: StoreApp
  @Bindable var model: Model
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var rows = [String: String]()
  @State private var retry = 0
  private let regions = ["de", "at", "ch", "us", "gb", "ca", "fr", "nl", "au"]

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      PanelHeading(title: L("Regional prices"), icon: "globe", done: { dismiss() })
      Text(item.trackName).font(.headline).foregroundStyle(.secondary)
      ScrollView {
        VStack(spacing: 0) {
          ForEach(regions, id: \.self) { iso in
            HStack {
              Text(iso.uppercased()).font(.caption.monospaced().bold()).frame(width: 32)
              Text(locale.localizedString(forRegionCode: iso.uppercased()) ?? iso)
              Spacer()
              if let value = rows[iso] {
                Text(value).monospacedDigit()
              } else {
                ProgressView().controlSize(.mini)
              }
            }.padding(.vertical, 8)
            Divider()
          }
        }
      }
      Button(L("Refresh")) { retry += 1 }
    }.padding(24).frame(width: 440, height: 480)
      .task(id: retry) {
        rows = [:]
        for batch in stride(from: 0, to: regions.count, by: 3) {
          await withTaskGroup(of: (String, StoreApp?, Bool).self) { group in
            for region in regions[batch..<min(regions.count, batch + 3)] {
              group.addTask {
                do {
                  return (
                    region,
                    try await Catalog.lookup(
                      ids: [item.id], country: region, language: InterfaceLanguage.current
                    ).first, true
                  )
                } catch { return (region, nil, false) }
              }
            }
            for await (region, app, success) in group where !Task.isCancelled {
              if let app {
                let value = app.price == 0 ? L("Free") : app.formattedPrice ?? "—"
                rows[region] = [value, app.currency].compactMap { $0 }.joined(separator: " · ")
                model.observe([app], region: region)
              } else {
                rows[region] = L(success ? "Not listed" : "Unavailable")
              }
            }
          }
          if Task.isCancelled { return }
        }
      }
  }
}

struct RelatedApps: View {
  let item: StoreApp
  @Bindable var model: Model
  @State private var matches = [StoreApp]()
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if !matches.isEmpty {
        SectionTitle(title: L("Similar apps"))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 248), spacing: 16)], spacing: 4) {
          ForEach(matches) { app in AppRow(item: app, model: model) }
        }
      }
    }.task(id: [String(item.id), model.country, model.language]) {
      matches = []
      guard let genre = item.primaryGenreId else { return }
      let apps =
        (try? await Catalog.apps(
          query: "", paid: false, country: model.country,
          language: InterfaceLanguage.current, genre: genre)) ?? []
      guard !Task.isCancelled else { return }
      matches = Array(apps.filter { $0.id != item.id }.prefix(8))
    }
  }
}
