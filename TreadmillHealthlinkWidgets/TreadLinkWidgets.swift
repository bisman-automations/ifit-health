import SwiftUI
import WidgetKit

@main
struct TreadLinkWidgets: WidgetBundle {
    var body: some Widget {
        WeeklyDistanceWidget()
        TreadmillLiveActivityWidget()
    }
}
