import SwiftUI

private let catalogBackground = Color(red: 248 / 255, green: 249 / 255, blue: 250 / 255)
private let detailBackground = Color(red: 232 / 255, green: 232 / 255, blue: 232 / 255)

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
                    Image("catalog-mascote")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 245, height: 245)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abrir catálogo")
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
                Text("Bem-vindo!")
                    .font(.title2.bold())
                    .padding(.horizontal, 21)
                    .padding(.bottom, 28)

                recentLaunches
                    .padding(.bottom, 30)

                Text("Categorias")
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 21)
                    .padding(.bottom, 20)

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

    @ViewBuilder
    private var recentLaunches: some View {
        let launches = CatalogLaunches(catalog: catalog, now: Date())
        if !launches.products.isEmpty {
            VStack(alignment: .leading, spacing: 11) {
                Text(launches.isToday ? "Lançamentos de hoje" : "Últimos lançamentos")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 21)

                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(launches.products) { product in
                            productLink(product).frame(width: 176)
                        }
                    }
                    .padding(.horizontal, 21)
                }
                .scrollIndicators(.hidden)
            }
        } else {
            catalogStatus(emptyTitle: "Nenhum lançamento disponível")
                .padding(.horizontal, 21)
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
                .background(.white, in: Capsule())

                Button {
                    searchFocused = false
                    searchQuery = ""
                    section = .products
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(.white, in: Circle())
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

    private func productLink(_ product: CatalogProduct) -> some View {
        NavigationLink(value: Route.product(product)) {
            VStack(alignment: .leading, spacing: 5) {
                Text(product.name)
                    .font(.body.weight(.semibold))
                Text(product.category.rawValue)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let price = product.price {
                    Text(price.formatted(.currency(code: "BRL").locale(Locale(identifier: "pt_BR"))))
                        .font(.subheadline.weight(.medium))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
            .padding(14)
            .background(detailBackground, in: .rect(cornerRadius: 19))
            .multilineTextAlignment(.leading)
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
                            .background(detailBackground, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        case let .seller(seller):
            detail(title: seller.name) {
                detailGroup("Detalhes do Vendedor", rows: [
                    ("Nome", seller.name),
                    ("Curso", seller.course ?? "Não informado")
                ])
                if seller.whatsapp != nil || seller.instagram != nil {
                    let contacts = [("WhatsApp", seller.whatsapp), ("Instagram", seller.instagram)]
                        .compactMap { label, value in value.map { (label, $0) } }
                    detailGroup("Contatos do Vendedor", rows: contacts)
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

    private func detailGroup(_ title: String, rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 8)

            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    if index > 0 { Divider() }
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(rows[index].0 + ":").fontWeight(.bold)
                        Spacer(minLength: 0)
                        Text(rows[index].1)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    .font(.title3)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(minHeight: 49)
                    .accessibilityElement(children: .combine)
                }
            }
            .background(detailBackground, in: .rect(cornerRadius: 17))
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            tab(.products, title: "Produtos")
            tab(.search, title: "Pesquisar")
        }
        .padding(4)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1) }
        .shadow(color: .black.opacity(0.06), radius: 9, y: 2)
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
            .background(selected ? Color.black.opacity(0.07) : .clear, in: Capsule())
            .foregroundStyle(selected && target == .search ? Color.blue : Color.primary)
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
                .background(.regularMaterial, in: Circle())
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

private struct CategoryCard: View {
    let category: CatalogCategory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle()
                .fill(detailBackground)
                .overlay {
                    Image(category.image)
                        .resizable()
                        .scaledToFill()
                }
                .frame(height: 89)
                .clipShape(.rect(cornerRadius: 19))
                .accessibilityHidden(true)
            Text(category.rawValue)
                .font(.body.weight(.semibold))
                .padding(.horizontal, 15)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

#Preview {
    BaseScreen()
}
