import SwiftUI
import PhotosUI
import UIKit

struct AddBabyView: View {
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(AuthViewModel.self) private var authVM
    @Environment(PregnancyViewModel.self) private var pregnancyVM
    @Environment(\.dismiss) private var dismiss

    @State private var showPregnancyRegistration = false
    @State private var photoItem: PhotosPickerItem?

    private var pregnancyVMHasActive: Bool {
        pregnancyVM.activePregnancy != nil
    }

    // H-8 (a11y XXXL): ViewThatFits로 horizontal/vertical 자동 분기.
    // 일반 Dynamic Type은 horizontal, accessibility size에서는 vertical로 wrap.
    @ViewBuilder
    private var pregnancyEntryHorizontal: some View {
        HStack(spacing: 12) {
            pregnancyEntryIcon
            pregnancyEntryText
            Spacer(minLength: 4)
            pregnancyEntryChevron
        }
    }

    @ViewBuilder
    private var pregnancyEntryVertical: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                pregnancyEntryIcon
                pregnancyEntryChevron
            }
            pregnancyEntryText
        }
    }

    private var pregnancyEntryIcon: some View {
        Image(systemName: "figure.and.child.holdinghands")
            .font(.title3)
            .foregroundStyle(AppColors.primaryAccent)
    }

    private var pregnancyEntryText: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("아직 태어나지 않았나요?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
            Text("임신 모드로 D-day · 주차 · 태동 기록")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
        }
    }

    private var pregnancyEntryChevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption)
            .foregroundStyle(.tertiary)
    }

    var body: some View {
        @Bindable var vm = babyVM

        NavigationStack {
            Form {
                if FeatureFlags.pregnancyModeEnabled {
                    Section {
                        Button {
                            showPregnancyRegistration = true
                        } label: {
                            ViewThatFits(in: .horizontal) {
                                pregnancyEntryHorizontal
                                pregnancyEntryVertical
                            }
                            .padding(.vertical, 2)
                        }
                        .accessibilityIdentifier("pregnancyEntryButton")
                        .accessibilityLabel("아직 태어나지 않았나요?")
                    }
                }

                Section {
                    HStack {
                        Spacer()
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            if let img = vm.babyPhoto {
                                Image(uiImage: img).resizable().scaledToFill()
                                    .frame(width: 88, height: 88).clipShape(Circle())
                            } else {
                                ZStack {
                                    Circle().fill(Color(.systemGray5)).frame(width: 88, height: 88)
                                    Image(systemName: "camera.fill").foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityLabel("아기 사진 선택")
                        Spacer()
                    }
                }

                Section("기본 정보") {
                    TextField("아기 이름", text: $vm.babyName)

                    DatePicker(
                        "생년월일",
                        selection: $vm.babyBirthDate,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    .environment(\.locale, Locale(identifier: "ko_KR"))

                    Picker("성별", selection: $vm.babyGender) {
                        ForEach(Baby.Gender.allCases, id: \.self) { gender in
                            Text("\(gender.emoji) \(gender.displayName)")
                                .tag(gender)
                        }
                    }
                }

                Section("추가 정보 (선택)") {
                    Picker("혈액형", selection: $vm.babyBloodType) {
                        Text("선택 안함").tag(Baby.BloodType?.none)
                        ForEach(Baby.BloodType.allCases, id: \.self) { type in
                            Text(type.rawValue).tag(Baby.BloodType?.some(type))
                        }
                    }
                }

                if let error = babyVM.errorMessage {
                    Section {
                        Text(error)
                            .foregroundStyle(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("아기 등록")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(babyVM.isLoading)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        babyVM.babyPhoto = img
                    }
                }
            }
            .sheet(isPresented: $showPregnancyRegistration, onDismiss: {
                // 임신 등록 성공 시 AddBabyView도 함께 닫기 + 미사용 babyVM 폼 잔재 제거
                if pregnancyVMHasActive {
                    babyVM.resetForm()
                    dismiss()
                }
            }) {
                PregnancyRegistrationView()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        babyVM.resetForm()
                        dismiss()
                    }
                    .disabled(babyVM.isLoading)   // 이미 보냈다 — 닫아도 아기는 등록된다
                }
                ToolbarItem(placement: .confirmationAction) {
                    if babyVM.isLoading {
                        ProgressView()
                            .accessibilityLabel("저장하는 중")
                    } else {
                        Button("저장", action: save)
                            .disabled(!babyVM.isFormValid)
                    }
                }
            }
        }
    }

    private func save() {
        guard let userId = authVM.currentUserId else { return }
        Task {
            await babyVM.addBaby(userId: userId)
            if babyVM.errorMessage == nil { dismiss() }
        }
    }
}
