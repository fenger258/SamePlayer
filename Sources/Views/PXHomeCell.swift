import SwiftUI

struct PXHomeCell: View {
    let item: PXMediaItem
    let status: PXProbeStatus
    let showCover: Bool

    private var typeBadge: some View {
        Group {
            if item.typeImage.hasPrefix("http") {
                AsyncImage(url: URL(string: item.typeImage)) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        Color.clear
                    }
                }
                .frame(width: 14, height: 14)
            } else if !item.typeImage.isEmpty {
                Image(systemName: item.typeImage)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(hex: item.typeColor.isEmpty ? "#FFFFFF" : item.typeColor))
            } else if !item.typeInfo.isEmpty {
                Text(item.typeInfo)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showCover {
                cover
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name.isEmpty ? "未命名" : item.name)
                    .font(.footnote.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)

                HStack(spacing: 6) {
                    if !item.plat.isEmpty {
                        Text(item.plat.uppercased())
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    if !item.hot.isEmpty {
                        Label(item.hot, systemImage: "flame.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color(hex: "#E5484D"))
                            .labelStyle(.titleAndIcon)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var cover: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemFill))

            AsyncImage(url: URL(string: item.image), transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    Image(systemName: "film")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(.secondary)
                default:
                    ProgressView().scaleEffect(0.8)
                }
            }

            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .center)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(alignment: .top, spacing: 4) {
                if item.type != "0" || !item.typeInfo.isEmpty || !item.typeImage.isEmpty {
                    HStack(spacing: 3) {
                        typeBadge
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.35), in: Capsule())
                }
                Spacer(minLength: 0)
                if !item.address.isEmpty {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                        .padding(3)
                }
            }
            .padding(6)
        }
        .aspectRatio(0.72, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }

    private var statusColor: Color {
        switch status {
        case .online: return Color(hex: "#33C759")
        case .offline: return Color(hex: "#FF5A5F")
        case .checking: return Color(hex: "#F5A623")
        case .unknown: return Color.gray.opacity(0.5)
        }
    }
}
