import SwiftUI
import PhotosUI
import UIKit

struct BabyDetailView: View {
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(AuthViewModel.self) private var authVM
    @Environment(\.dismiss) private var dismiss

    let baby: Baby

    @State private var name: String = ""
    @State private var birthDate = Date()
    @State private var gender: Baby.Gender = .male
    @State private var bloodType: Baby.BloodType?
    @State private var showDeleteAlert = false
    @State private var isSaving = false
    @State private var savedMessage: String?
    @State private var photoItem: PhotosPickerItem?
    @State private var newPhoto: UIImage?

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Group {
                            if let img = newPhoto {
                                Image(uiImage: img).resizable().scaledToFill()
                            } else if let url = baby.photoURL {
                                CachedAsyncImage(url: url, size: CGSize(width: 88, height: 88)) {
                                    photoPlaceholder
                                }
                            } else {
                                photoPlaceholder
                            }
                        }
                        .frame(width: 88, height: 88).clipShape(Circle())
                    }
                    .accessibilityLabel("아기 사진 변경")
                    Spacer()
                }
            }

            Section("기본 정보") {
                TextField("이름", text: $name)

                DatePicker(
                    "생년월일",
                    selection: $birthDate,
                    in: ...Date(),
                    displayedComponents: .date
                )
                .environment(\.locale, Locale(identifier: "ko_KR"))

                Picker("성별", selection: $gender) {
                    ForEach(Baby.Gender.allCases, id: \.self) { g in
                        Text("\(g.emoji) \(g.displayName)").tag(g)
                    }
                }
            }

            Section("추가 정보") {
                Picker("혈액형", selection: $bloodType) {
                    Text("선택 안함").tag(Baby.BloodType?.none)
                    ForEach(Baby.BloodType.allCases, id: \.self) { type in
                        Text(type.rawValue).tag(Baby.BloodType?.some(type))
                    }
                }

                HStack {
                    Text("나이")
                    Spacer()
                    Text(baby.ageText)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("등록일")
                    Spacer()
                    Text(DateFormatters.fullDate.string(from: baby.createdAt))
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("저장") {
                    save()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
            }

            Section {
                Button(role: .destructive) {
                    showDeleteAlert = true
                } label: {
                    Label("아기 삭제", systemImage: "trash.fill")
                }
            }
        }
        .navigationTitle(baby.name)
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) {
            if let msg = savedMessage {
                Text(msg)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut, value: savedMessage)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    newPhoto = img
                }
            }
        }
        .onAppear {
            name = baby.name
            birthDate = baby.birthDate
            gender = baby.gender
            bloodType = baby.bloodType
        }
        .alert("아기 삭제", isPresented: $showDeleteAlert) {
            Button("취소", role: .cancel) {}
            Button("삭제", role: .destructive) {
                Task {
                    guard let currentUserId = authVM.currentUserId else { return }
                    // 주인만 지운다 — 공유받은 아기면 뷰모델이 아무것도 지우지 않는다(2026-11-14 검토)
                    await babyVM.deleteBaby(baby, currentUserId: currentUserId)
                    // 지우기가 끝났으면(실패하면 목록에 되돌아온다) 그 아기의 도는 타이머도 끝낸다 — 저장할 곳이 없다
                    if !babyVM.babies.contains(where: { $0.id == baby.id }) {
                        activityVM.discardRunningTimer(ofBaby: baby.id)
                    }
                    dismiss()
                }
            }
        } message: {
            Text("\(baby.name)의 모든 기록이 삭제됩니다. 되돌릴 수 없습니다.")
        }
    }

    private var photoPlaceholder: some View {
        ZStack {
            Circle().fill(Color(.systemGray5))
            Image(systemName: "camera.fill").foregroundStyle(.secondary)
        }
    }

    private func save() {
        guard let currentUserId = authVM.currentUserId else { return }
        // 수정 대상 아기의 owner 경로 직접 사용 (RC1: 비선택 공유 아기 오수정 방지)
        let userId = BabyViewModel.ownerUserId(for: baby, currentUserId: currentUserId) ?? currentUserId
        isSaving = true
        var updated = baby
        updated.name = name.trimmingCharacters(in: .whitespaces)
        updated.birthDate = birthDate
        updated.gender = gender
        updated.bloodType = bloodType
        Task {
            await babyVM.updateBaby(updated, photo: newPhoto, userId: userId)
            isSaving = false
            if babyVM.errorMessage == nil {
                withAnimation { savedMessage = "\(updated.name) 정보 저장됨" }
                try? await Task.sleep(for: .seconds(1.5))
                dismiss()
            }
        }
    }
}
