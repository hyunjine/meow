import MeowCore
import SwiftUI

/// 주간 업무 보고.
struct WeeklyScreen: View {
    let app: AppModel
    @FocusState private var focus: DraftKind?
    @State private var confirmation: Confirmation?

    private var model: WeeklyModel { app.weekly }

    var body: some View {
        Page(app: app, screen: .weeklyReport, isPullPaused: focus != nil) {
            if app.microsoft.isConnected || model.showsStoredResult {
                if model.reportName == nil || model.isEditingName {
                    NameForm(model: model)
                } else {
                    result
                }
                AccountLine(app: app) { confirmation = app.signOutConfirmation }
            } else {
                ConnectMicrosoft(app: app, symbol: "link", title: "Microsoft 계정을 연결하면 주간회의 문서를 찾아 실적 초안을 만들어 드려요",
                                 message: "회사 계정으로 로그인하면 메일 · OneDrive 의 주간회의 자료를 읽어요")
            }
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            // 입력하는 동안에는 버튼이 키보드 위에 붙는다.
            if focus != nil, let found = model.found {
                WeeklyActions(model: model, found: found, publish: askPublish).padding(.horizontal, Metric.pageMargin).padding(.vertical, 8).background(.bar)
            }
        }
        #endif
        .confirm($confirmation)
    }

    @ViewBuilder private var result: some View {
        #if os(macOS)
        HStack(alignment: .top, spacing: 20) {
            if !model.weeks.isEmpty {
                VStack(spacing: 2) { ForEach(model.weeks) { WeekRow(week: $0, select: model.select) } }.panel(padding: 8).frame(width: Metric.sideListWidth)
            }
            document
        }
        #else
        if !model.weeks.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) { ForEach(model.weeks) { WeekRow(week: $0, select: model.select) } }.padding(.horizontal, Metric.pageMargin)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Metric.pageMargin)
        }
        document
        #endif
    }

    @ViewBuilder private var document: some View {
        if let past = model.past {
            PastCard(past: past, back: model.showThisWeek, retry: model.retryPast)
        } else {
            switch model.content {
            case .found(let found): DocumentCard(model: model, found: found, focus: $focus, publish: askPublish)
            case .notFound:
                StateMessage(symbol: "envelope", title: "이번 주 보고 메일을 아직 찾지 못했어요", message: "메일을 받은 뒤 \(Self.syncGuide) 초안을 만들어 드려요")
            case .idle where !model.isSyncing:
                StateMessage(symbol: "doc.text.magnifyingglass", title: "아직 동기화 안 함", message: "\(Self.syncGuide) 이번 주 문서를 찾아 실적 초안을 만들어 드려요")
            case .failed(let message) where !model.isSyncing: FailureArea(title: "동기화하지 못했어요", message: message, retry: model.syncIfIdle)
            case .idle, .failed: LoadingArea(text: "이번 주 문서를 불러오는 중…")
            }
        }
    }

    private func askPublish() {
        focus = nil
        confirmation = Confirmation(title: "문서에 반영", message: "공용 문서의 내 칸(실적 · 계획)만 바꿔요. 반영할까요?", action: "반영", isDestructive: false, perform: model.publish)
    }

    #if os(macOS)
    private static let syncGuide = "오른쪽 위 동기화를 누르면"
    #else
    private static let syncGuide = "아래로 당겨 새로고침하면"
    #endif
}

/// W-06 주차 목록 한 줄 (맥) · 칩 (아이폰).
private struct WeekRow: View {
    let week: WeeklyModel.Week
    let select: (WeeklyModel.Week) -> Void

    #if os(macOS)
    private let radius: CGFloat = 8
    #else
    private let radius: CGFloat = 16
    #endif

    var body: some View {
        Button { select(week) } label: { content }
            .buttonStyle(.tap(in: .rect(cornerRadius: radius), cover: Cover.row))
            // 이번 주는 지난 주차를 보고 있을 때만 눌린다.
            .disabled(week.isThisWeek && week.isSelected)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(week.isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        HStack {
            VStack(alignment: .leading, spacing: 2) { name; range }
            Spacer(minLength: 4)
            if let badge = week.badge { ChipView(badge.chip) } else { Text("—").foregroundStyle(.secondary).padding(.trailing, 6).accessibilityHidden(true) }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(week.isSelected ? Color.blue.opacity(0.1) : .clear, in: .rect(cornerRadius: radius))
        .contentShape(.rect)
        #else
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                name
                if let badge = week.badge { ChipView(badge.chip) }
            }
            .frame(minHeight: 24)
            range
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(week.isSelected ? AnyShapeStyle(Color.blue.opacity(0.12)) : AnyShapeStyle(.white), in: .rect(cornerRadius: radius))
        .overlay { if week.isSelected { RoundedRectangle(cornerRadius: radius).strokeBorder(.blue.opacity(0.6)) } }
        #endif
    }

    private var name: some View {
        Text(week.isThisWeek ? "W\(week.number) · 이번 주" : "W\(week.number)").font(Metric.body.weight(.semibold))
            .foregroundStyle(week.isThisWeek ? .blue : .primary)
    }

    private var range: some View { Text(week.monday.workWeekLabel).font(Metric.meta).foregroundStyle(.secondary) }
}

private extension WeeklyModel.Badge {
    var chip: Chip {
        switch self {
        case .waiting: Chip("메일 대기", .orange)
        case .done: Chip("반영 완료", .green)
        case .draft: Chip("초안", .orange)
        case .empty: Chip("미작성", .gray)
        }
    }
}

/// W-07 이번 주 문서.
private struct DocumentCard: View {
    let model: WeeklyModel
    let found: WeeklyModel.Found
    let focus: FocusState<DraftKind?>.Binding
    let publish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: found.row.title, note: "Word 문서 미리보기 · 편집 가능")
            RowTable(header: found.row.header, resultIsDraft: found.resultIsDraft, planIsDraft: found.planIsDraft) {
                editor(.result, \.resultText, "이번 주 실적을 입력해 주세요", model.editResult)
            } plan: {
                editor(.plan, \.planText, "다음 주 계획을 입력해 주세요", model.editPlan)
            }
            if !found.row.found {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("표에서 '\(model.reportName ?? "")' 행을 찾지 못했어요. 표에 적힌 이름과 같은지 확인해 주세요").foregroundStyle(.red).textSelection(.enabled)
                    LinkButton(title: "이름 바꾸기", action: model.startEditingName)
                }
                .font(Metric.meta)
            }
            ForEach(found.notes, id: \.self) { note in
                switch note {
                case .problem(let text): Text(text).foregroundStyle(Color.orangeText)
                case .fallback(let text): Text(text).foregroundStyle(.secondary)
                }
            }
            .font(Metric.meta).textSelection(.enabled)
            #if os(macOS)
            HStack(spacing: 8) {
                OpenOriginal(url: found.thisWeek.doc.webUrl)
                Spacer()
                message
                WeeklyActions(model: model, found: found, publish: publish)
            }
            #else
            HStack(spacing: 10) {
                OpenOriginal(url: found.thisWeek.doc.webUrl)
                message
            }
            if focus.wrappedValue == nil { WeeklyActions(model: model, found: found, publish: publish) }
            #endif
        }
        .panel()
        .frame(maxWidth: .infinity)
    }

    private func editor(_ kind: DraftKind, _ text: KeyPath<WeeklyModel.Found, String>, _ placeholder: String, _ edit: @escaping (String) -> Void) -> some View {
        // 그릴 때의 값을 붙잡아 두면 한 글자 칠 때마다 커서가 끝으로 튄다. 늘 지금 값을 읽는다.
        GrowingEditor(text: Binding(get: { model.found?[keyPath: text] ?? "" }, set: { edit($0) }), placeholder: placeholder)
            .focused(focus, equals: kind)
            .disabled(!found.row.found)
            .accessibilityLabel(kind == .result ? "실적" : "계획")
    }

    @ViewBuilder private var message: some View {
        switch found.message {
        case .done(let text): Text(text).font(Metric.meta).foregroundStyle(Color.greenText).textSelection(.enabled)
        case .failed(let text): Text(text).font(Metric.meta).foregroundStyle(.red).textSelection(.enabled)
        case nil: EmptyView()
        }
    }
}

/// 초안 다시 생성 · 문서에 반영.
private struct WeeklyActions: View {
    let model: WeeklyModel
    let found: WeeklyModel.Found
    let publish: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            #if os(macOS)
            BusyButton(title: "초안 다시 생성", isBusy: found.isDrafting, action: model.regenerateDraft).secondaryButton().disabled(!model.canDraft)
            BusyButton(title: "문서에 반영", isBusy: found.isSaving, action: publish).primaryButton().disabled(!model.canPublish)
            #else
            WideButton(title: "초안 다시 생성", isBusy: found.isDrafting, action: model.regenerateDraft).disabled(!model.canDraft)
            WideButton(title: "문서에 반영", isPrimary: true, isBusy: found.isSaving, action: publish).disabled(!model.canPublish)
            #endif
        }
    }
}

/// W-11 지난 주차. 읽기만 한다.
private struct PastCard: View {
    let past: WeeklyModel.Past
    let back: () -> Void
    let retry: () -> Void

    var body: some View {
        let title = "W\(past.doc.week) · \(past.doc.monday(near: .today).workWeekLabel)"
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: title, note: "지난 주차 · 읽기 전용")
            switch past.state {
            case .loading: LoadingLabel(text: "문서를 불러오는 중…").padding(.vertical, 40)
            case .failed(let message):
                VStack(spacing: 10) {
                    Text("문서를 읽지 못했어요: \(message)").foregroundStyle(.red).multilineTextAlignment(.center).textSelection(.enabled)
                    Button("다시 시도", action: retry).primaryButton()
                }
                .font(Metric.body).frame(maxWidth: .infinity).padding(.vertical, 32)
            case .loaded(let row):
                Text(row.title).font(Metric.meta).foregroundStyle(.secondary).textSelection(.enabled)
                if !row.found || row.results.isEmpty && row.plans.isEmpty {
                    Text("이 주에는 작성한 내용이 없어요").font(Metric.body).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    RowTable(header: row.header) { cell(row.results) } plan: { cell(row.plans) }
                }
            }
            HStack {
                LinkButton(title: "이번 주로 돌아가기", action: back).font(Metric.body)
                Spacer()
                OpenOriginal(url: past.doc.webUrl)
            }
        }
        .panel()
        .frame(maxWidth: .infinity)
    }

    private func cell(_ lines: [String]) -> some View {
        Text(lines.isEmpty ? "—" : lines.joined(separator: "\n")).font(Metric.body).lineSpacing(3).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
    }
}

private struct CardHeader: View {
    let title: String
    let note: String

    var body: some View {
        #if os(macOS)
        HStack(alignment: .firstTextBaseline) {
            name
            Spacer()
            Text(note).font(Metric.meta).foregroundStyle(.secondary)
        }
        #else
        VStack(alignment: .leading, spacing: 4) {
            name
            Text(note).font(Metric.meta).foregroundStyle(.secondary)
        }
        #endif
    }

    private var name: some View { Text(title).font(Metric.heading).textSelection(.enabled).accessibilityAddTraits(.isHeader) }
}

/// 실적 · 계획 두 줄 표. 맥은 이름이 왼쪽, 아이폰은 위에 온다.
private struct RowTable<ResultCell: View, PlanCell: View>: View {
    let header: WeeklyHeader
    var resultIsDraft = false
    var planIsDraft = false
    @ViewBuilder let result: ResultCell
    @ViewBuilder let plan: PlanCell

    #if os(macOS)
    private let radius: CGFloat = 8
    #else
    private let radius: CGFloat = 14
    #endif

    var body: some View {
        VStack(spacing: 0) {
            row(header.result.label, resultIsDraft) { result }
            Divider()
            row(header.plan.label, planIsDraft) { plan }
        }
        .clipShape(.rect(cornerRadius: radius))
        .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.hairline) }
    }

    private func row(_ label: String, _ isDraft: Bool, @ViewBuilder cell: () -> some View) -> some View {
        #if os(macOS)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(Metric.body.weight(.semibold)).textSelection(.enabled)
                if isDraft { ChipView(Chip("초안", .orange)) }
            }
            .padding(14)
            // 좁은 창에서는 입력칸과 반씩 나눈다.
            .frame(maxWidth: 232, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.black.opacity(0.035))
            cell()
        }
        .fixedSize(horizontal: false, vertical: true)
        #else
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(label).font(.subheadline.weight(.semibold))
                if isDraft { ChipView(Chip("초안", .orange)) }
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(Color.black.opacity(0.05))
            cell()
        }
        #endif
    }
}

/// 내용만큼 늘어나는 여러 줄 입력칸.
private struct GrowingEditor: View {
    @Binding var text: String
    let placeholder: String

    // TextEditor 가 스스로 두는 안쪽 여백.
    #if os(macOS)
    private let inset = EdgeInsets(top: 0, leading: 5, bottom: 0, trailing: 5)
    #else
    private let inset = EdgeInsets(top: 8, leading: 5, bottom: 8, trailing: 5)
    #endif

    var body: some View {
        Text(text.isEmpty ? placeholder : text + " ")
            .foregroundStyle(.secondary)
            .opacity(text.isEmpty ? 1 : 0)
            .padding(inset)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
            .accessibilityHidden(true)
            .overlay { TextEditor(text: $text).scrollContentBackground(.hidden).scrollDisabled(true) }
            .font(Metric.body)
            .lineSpacing(3)
            #if os(macOS)
            .padding(.vertical, 8).padding(.horizontal, 4)
            .background(.white, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.black.opacity(0.2)) }
            .padding(10)
            #else
            .padding(.horizontal, 9).padding(.vertical, 4)
            #endif
    }
}

/// W-02 표에 적힌 내 이름.
private struct NameForm: View {
    let model: WeeklyModel
    @State private var name = ""
    @FocusState private var isFocused: Bool

    private var isBlank: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("보고서 표의 내 이름").font(Metric.rowTitle).accessibilityAddTraits(.isHeader)
            Text("주간회의 문서 표에서 내 행을 찾을 때 써요. 표에 적힌 이름 그대로 입력해 주세요").font(Metric.body).foregroundStyle(.secondary)
            #if os(macOS)
            HStack(spacing: 8) {
                field.textFieldStyle(.roundedBorder).controlSize(.large).frame(width: 300)
                Button("저장", action: save).primaryButton().disabled(isBlank)
                if model.reportName != nil { Button("취소", action: model.cancelEditingName).buttonStyle(.link).pointerStyle(.link) }
            }
            .onExitCommand(perform: model.cancelEditingName)
            #else
            field.submitLabel(.done).autocorrectionDisabled()
                .padding(.horizontal, 14).frame(minHeight: 48).background(Color(.systemGray6), in: .rect(cornerRadius: 14))
            HStack(spacing: 8) {
                WideButton(title: "저장", isPrimary: true, action: save).disabled(isBlank)
                if model.reportName != nil { WideButton(title: "취소", action: model.cancelEditingName) }
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
        .onAppear {
            name = model.reportName ?? ""
            // 아이폰은 탭에 들어올 때마다 키보드가 올라오지 않게, 이름을 바꾸려고 누른 때만.
            #if os(macOS)
            isFocused = true
            #else
            isFocused = model.isEditingName
            #endif
        }
    }

    private var field: some View { TextField("예: 양현진", text: $name).focused($isFocused).onSubmit(save) }

    private func save() {
        guard !isBlank else { return }
        model.saveName(name)
    }
}

/// 연결된 계정 · 표 이름.
private struct AccountLine: View {
    let app: AppModel
    let signOut: () -> Void

    var body: some View {
        let isEditing = app.weekly.reportName == nil || app.weekly.isEditingName
        FlowLayout(spacing: 6) {
            if case .connected(let email) = app.microsoft.state { Text("연결됨 · \(email)").foregroundStyle(.secondary) } else { Text("연결하는 중이에요").foregroundStyle(.secondary) }
            if let name = app.weekly.reportName, !isEditing {
                Text("· 표 이름 \(name)").foregroundStyle(.secondary)
                LinkButton(title: "이름 바꾸기", action: app.weekly.startEditingName)
            }
            Text("·").foregroundStyle(.secondary).accessibilityHidden(true)
            LinkButton(title: "로그아웃", action: signOut)
        }
        .font(Metric.meta)
        #if os(macOS)
        .frame(maxWidth: .infinity, alignment: .trailing)
        #endif
    }
}

private struct LinkButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).fontWeight(.semibold).foregroundStyle(.blue).touchTarget() }.buttonStyle(.tap(in: .rect(cornerRadius: 4)))
    }
}

struct OpenOriginal: View {
    let url: String?
    @Environment(\.openURL) private var openURL
    var body: some View {
        if let url = url.flatMap(URL.init) { Button("원본 보기 ↗") { openURL(url) }.secondaryButton() }
    }
}
