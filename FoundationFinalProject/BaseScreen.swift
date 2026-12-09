import SwiftUI
import UIKit

private let catalogBackground = Color(red: 250 / 255, green: 245 / 255, blue: 236 / 255)
private let detailBackground = Color(red: 255 / 255, green: 252 / 255, blue: 247 / 255)
private let catalogInk = Color(red: 43 / 255, green: 30 / 255, blue: 25 / 255)
private let catalogAccent = Color(red: 158 / 255, green: 52 / 255, blue: 28 / 255)
private let catalogLine = catalogInk.opacity(0.10)

struct BaseScreen: View {
    private enum Section { case products, search }
    private enum Route: Hashable {
        case category(CatalogCategory)
        case product(CatalogProduct)
        case seller(CatalogSeller)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash = true
    @State private var section = Section.products
    @State private var catalogPath: [Route] = []
    @State private var searchPath: [Route] = []
    @State private var catalog: [CatalogProduct] = []
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var searchQuery = ""
    @FocusState private var searchFocused: Bool

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        Group {
            if showSplash {
                Button(action: finishSplash) {
                    VStack(spacing: 12) {
                        Image("catalog-mascote")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 245, height: 245)
                            .accessibilityHidden(true)
                        Text("Biscuit")
                            .font(.largeTitle.weight(.heavy))
                            .foregroundStyle(catalogInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Biscuit, abrir catálogo")
                .task {
                    do {
                        try await Task.sleep(for: .milliseconds(1100))
                        finishSplash()
                    } catch { }
                }
            } else {
                navigation
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if !searchFocused { tabBar }
                    }
            }
        }
        .background(catalogBackground.ignoresSafeArea())
        .preferredColorScheme(.light)
        .foregroundStyle(catalogInk)
        .tint(catalogAccent)
        .task { await reloadCatalog() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await reloadCatalog() }
            }
        }
    }

    private var launchedProducts: [CatalogProduct] {
        let now = Date()
        return catalog.filter { $0.launchedAt <= now }
    }

    private func reloadCatalog() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let updated = try await NotionService().fetchCatalog()
            try Task.checkCancellation()
            catalog = updated
            loadError = nil
        } catch {
            guard !Task.isCancelled else { return }
            loadError = (error as? NotionService.NotionError)?.errorDescription
                ?? "Não foi possível atualizar o catálogo. Tente novamente."
        }
    }

    @ViewBuilder
    private var navigation: some View {
        switch section {
        case .products:
            NavigationStack(path: $catalogPath) {
                categories.navigationDestination(for: Route.self, destination: destination)
            }
        case .search:
            NavigationStack(path: $searchPath) {
                search.navigationDestination(for: Route.self, destination: destination)
            }
        }
    }

    private var categories: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                featuredProducts
                    .padding(.bottom, 27)

                Text("Categorias")
                    .font(.title2.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 21)
                    .padding(.bottom, 14)

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(CatalogCategory.allCases) { category in
                        NavigationLink(value: Route.category(category)) {
                            CategoryCard(category: category)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }
            .padding(.top, 16)
            .padding(.bottom, 16)
        }
        .refreshable { await reloadCatalog() }
        .background(catalogBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var featuredProducts: some View {
        let products = CatalogLaunches(catalog: catalog, now: Date()).products

        return VStack(alignment: .leading, spacing: 13) {
            Text("Destaques")
                .font(.largeTitle.weight(.heavy))
                .tracking(-0.8)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 21)

            if products.isEmpty {
                catalogStatus(emptyTitle: "Nenhum destaque disponível")
                    .padding(.horizontal, 21)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(products) { product in
                            productLink(product, photoHeight: 164)
                                .containerRelativeFrame(.horizontal) { width, _ in
                                    min(width * 0.70, 320)
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 21, for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }

    private func overview(_ category: CatalogCategory) -> some View {
        let products = launchedProducts.filter { $0.category == category }

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    backButton
                    Text(category.rawValue)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 16)

                if products.isEmpty {
                    catalogStatus(emptyTitle: "Nenhum produto disponível nesta categoria")
                        .padding(.horizontal, 16)
                } else {
                    productGrid(products)
                }
            }
            .padding(.vertical, 16)
        }
        .refreshable { await reloadCatalog() }
        .background(catalogBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private func catalogStatus(emptyTitle: String) -> some View {
        if isLoading {
            ProgressView("Carregando catálogo…")
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if let loadError {
            VStack(alignment: .leading, spacing: 8) {
                Text(loadError)
                    .foregroundStyle(.secondary)
                Button("Tentar novamente") {
                    Task { await reloadCatalog() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(emptyTitle)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func productGrid(_ products: [CatalogProduct]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            ForEach(products) { product in
                productLink(product)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
    }

    private var search: some View {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let products = launchedProducts
        let results = query.isEmpty ? products : products.filter { $0.matches(query) }

        return VStack(spacing: 13) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Pesquisar", text: $searchQuery)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .onSubmit { searchFocused = false }
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("Limpar pesquisa")
                    }
                }
                .padding(.horizontal, 13)
                .frame(height: 48)
                .background(detailBackground, in: Capsule())
                .overlay { Capsule().strokeBorder(catalogLine) }

                Button {
                    searchFocused = false
                    searchQuery = ""
                    section = .products
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(detailBackground, in: Circle())
                        .overlay { Circle().strokeBorder(catalogLine) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar pesquisa")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            if products.isEmpty {
                catalogStatus(emptyTitle: "Nenhum produto disponível")
                    .padding(.horizontal, 18)
            } else if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    productGrid(results)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await reloadCatalog() }
            }

            Spacer(minLength: 0)
        }
        .background(catalogBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func productLink(_ product: CatalogProduct, photoHeight: CGFloat = 128) -> some View {
        NavigationLink(value: Route.product(product)) {
            VStack(alignment: .leading, spacing: 0) {
                CatalogPhoto(url: product.imageURL, assetName: product.imageAssetName, height: photoHeight)

                VStack(alignment: .leading, spacing: 6) {
                    Text(product.category.rawValue)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(product.name)
                        .font(.headline.weight(.bold))
                        .lineLimit(2, reservesSpace: photoHeight == 128)
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        if let price = product.price {
                            Text(price.formatted(.currency(code: "BRL").locale(Locale(identifier: "pt_BR"))))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(catalogAccent)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.bold))
                            .accessibilityHidden(true)
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(detailBackground)
            .clipShape(.rect(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(catalogLine) }
            .multilineTextAlignment(.leading)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case let .category(category):
            overview(category)
        case let .product(product):
            detail(title: product.name) {
                CatalogPhoto(url: product.imageURL, assetName: product.imageAssetName, height: 240)
                    .clipShape(.rect(cornerRadius: 22))
                detailGroup("Detalhes do Produto", rows: [
                    ("Produto", product.name),
                    ("Descrição", product.description ?? "Não informada"),
                    ("Valor", product.price?.formatted(.currency(code: "BRL").locale(Locale(identifier: "pt_BR"))) ?? "Não informado")
                ])
                if let seller = product.seller {
                    NavigationLink(value: Route.seller(seller)) {
                        Text("Informações do vendedor")
                            .font(.title3.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 60)
                            .foregroundStyle(.white)
                            .background(catalogAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        case let .seller(seller):
            detail(title: seller.name) {
                CatalogPhoto(url: seller.imageURL, assetName: seller.imageAssetName,
                             height: 132, placeholder: "person.crop.circle")
                    .frame(width: 132)
                    .clipShape(Circle())
                    .frame(maxWidth: .infinity)
                detailGroup("Detalhes do Vendedor", rows: [
                    ("Nome", seller.name),
                    ("Curso", seller.course ?? "Não informado")
                ])
                let contacts = [("WhatsApp", seller.whatsapp), ("Instagram", seller.instagram)]
                    .compactMap { label, value in value.map { (label, $0) } }
                if contacts.isEmpty {
                    Text("Nenhum contato informado")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    detailGroup("Contatos do Vendedor", rows: contacts, copyable: true)
                }
            }
        }
    }

    private func detail<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                backButton
                Text(title)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                content()
            }
            .padding(16)
        }
        .background(catalogBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func detailGroup(_ title: String, rows: [(String, String)], copyable: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 8)

            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    if index > 0 { Divider() }
                    let (label, value) = rows[index]
                    if copyable {
                        CopyContactRow(label: label, value: value)
                    } else {
                        CatalogDetailRow(label: label, value: value)
                            .accessibilityElement(children: .combine)
                    }
                }
            }
            .background(detailBackground, in: .rect(cornerRadius: 17))
            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(catalogLine) }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            tab(.products, title: "Produtos")
            tab(.search, title: "Pesquisar")
        }
        .padding(5)
        .background(catalogInk, in: Capsule())
        .shadow(color: catalogInk.opacity(0.22), radius: 12, y: 4)
        .padding(.top, 6)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity)
    }

    private func tab(_ target: Section, title: String) -> some View {
        let selected = section == target
        return Button {
            if selected {
                if target == .products { catalogPath.removeAll() } else { searchPath.removeAll() }
            }
            searchFocused = false
            section = target
        } label: {
            VStack(spacing: 3) {
                if target == .products {
                    Image("catalog-tab")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 23)
                } else {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22, weight: .medium))
                        .frame(height: 23)
                }
                Text(title).font(.caption2.weight(.semibold))
            }
            .frame(width: 88, height: 48)
            .background(selected ? detailBackground : .clear, in: Capsule())
            .foregroundStyle(selected ? catalogInk : Color.white)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var backButton: some View {
        Button {
            switch section {
            case .products: _ = catalogPath.popLast()
            case .search: _ = searchPath.popLast()
            }
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(detailBackground, in: Circle())
                .overlay { Circle().strokeBorder(catalogLine) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Voltar")
    }

    private func finishSplash() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            showSplash = false
        }
    }
}

private struct CatalogDetailRow: View {
    let label: String
    let value: String
    var icon: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label + ":").fontWeight(.bold)
            Spacer(minLength: 0)
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
            if let icon {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(catalogAccent)
                    .accessibilityHidden(true)
            }
        }
        .font(.title3)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 49)
    }
}

private struct CopyContactRow: View {
    let label: String
    let value: String
    @State private var copiedAt: Date?

    var body: some View {
        Button {
            UIPasteboard.general.string = value
            copiedAt = Date()
            UIAccessibility.post(notification: .announcement, argument: "\(label) copiado")
        } label: {
            CatalogDetailRow(label: label, value: value, icon: copiedAt == nil ? "document.on.document" : "checkmark")
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copiar \(label)")
        .accessibilityValue(value)
        .task(id: copiedAt) {
            guard copiedAt != nil else { return }
            do {
                try await Task.sleep(for: .seconds(2))
                copiedAt = nil
            } catch is CancellationError {
                // A nova cópia inicia seu próprio período de confirmação.
            } catch {}
        }
    }
}

private struct CatalogPhoto: View {
    let url: URL?
    let assetName: String?
    let height: CGFloat
    var placeholder = "photo"

    var body: some View {
        Rectangle()
            .fill(catalogInk.opacity(0.06))
            .frame(height: height)
            .overlay {
                if let url {
                    AsyncImage(url: url) { phase in
                        if let picture = phase.image {
                            picture.resizable().scaledToFill()
                        } else {
                            localPhoto
                        }
                    }
                } else {
                    localPhoto
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var localPhoto: some View {
        if let assetName, let picture = UIImage(named: assetName) {
            Image(uiImage: picture).resizable().scaledToFill()
        } else {
            Image(systemName: placeholder)
                .font(.title2)
                .foregroundStyle(.secondary)
        }
    }
}

private struct CategoryCard: View {
    let category: CatalogCategory

    var body: some View {
        Rectangle()
            .fill(catalogInk)
            .frame(height: 105)
            .overlay {
                Image(category.image)
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
            }
            .overlay {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.86)],
                    startPoint: .center,
                    endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(category.rawValue)
                        .font(.subheadline.weight(.bold))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                .padding(11)
            }
            .clipShape(.rect(cornerRadius: 17))
            .contentShape(.rect(cornerRadius: 17))
    }
}

#Preview {
    BaseScreen()
}
