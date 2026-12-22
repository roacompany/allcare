import Foundation

/// 위젯의 묶음 그림 이름 — 앱의 Activity.ActivityCategory.icon 과 같은 이름(105 · 위젯은 Activity 를 못 본다).
/// 이 파일은 앱과 위젯이 같이 컴파일한다(project.yml · WidgetLink.swift 와 같은 길) — 둘이 같은지는 시험 test_categoryIcon_sameInAppAndWidget 이 본다.
enum WidgetCategoryIcon {
    static let feeding = "waterbottle.fill"
    static let sleep = "moon.zzz.fill"
    static let diaper = "humidity.fill"
}
