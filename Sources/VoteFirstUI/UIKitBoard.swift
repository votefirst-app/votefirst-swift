#if canImport(UIKit) && !os(watchOS)
import SwiftUI
import UIKit

/// The board as a view controller: presented or on a tab it brings its own navigation bar, pushed it uses the existing one.
public final class FeedbackViewController: UIViewController {
    private let slug: String?
    private let heading: String?

    public init(board slug: String? = nil, title: String? = nil) {
        self.slug = slug
        self.heading = title
        super.init(nibName: nil, bundle: nil)
        self.title = title
        tabBarItem = UITabBarItem(title: title ?? "Feedback", image: UIImage(systemName: "lightbulb"), selectedImage: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("FeedbackViewController is made in code")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()

        let board = FeedbackView(board: slug, title: heading)
        let hosted = UIHostingController(
            rootView: navigationController == nil ? AnyView(board) : AnyView(board.inline)
        )

        addChild(hosted)
        hosted.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosted.view)
        NSLayoutConstraint.activate([
            hosted.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosted.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hosted.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosted.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hosted.didMove(toParent: self)
    }
}

public extension VoteFirst {
    /// Present it with VoteFirst.viewController().
    static func viewController(board slug: String? = nil, title: String? = nil) -> UIViewController {
        FeedbackViewController(board: slug, title: title)
    }
}
#endif
