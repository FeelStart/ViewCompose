import ViewCompose
import UIKit

/// 场景 1：原生 UIView 零 AutoLayout 编排（直接调用 view.applyLayout + 自动显隐）
final class NativeUIViewDemoViewController: UIViewController {
    private let statusLabel = UILabel()
    private let vipLabel = UILabel()
    private let vipSwitch = UISwitch()
    private let compactLabel = UILabel()
    private let compactSwitch = UISwitch()
    private let cardView = UIView()

    private let avatarView = UILabel()
    private let onlineDot = UIView()
    private let nameLabel = UILabel()
    private let vipBadge = UILabel()
    private let bioLabel = UILabel()
    private let followButton = UIButton(type: .system)
    private let inputField = UITextField()
    private let noticeLabel = UILabel()
    private let submitButton = UIButton(type: .system)

    private var isFollowing = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = uiColor(0xF8FAFC)

        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = uiColor(0x475569)
        statusLabel.numberOfLines = 0

        vipLabel.text = "VIP 徽章"
        vipLabel.font = .systemFont(ofSize: 14, weight: .medium)
        vipSwitch.isOn = true
        vipSwitch.addTarget(self, action: #selector(relayoutCard), for: .valueChanged)

        compactLabel.text = "紧凑模式"
        compactLabel.font = .systemFont(ofSize: 14, weight: .medium)
        compactSwitch.isOn = false
        compactSwitch.addTarget(self, action: #selector(relayoutCard), for: .valueChanged)

        cardView.backgroundColor = .white
        cardView.layer.cornerRadius = 16
        cardView.layer.borderWidth = 1
        cardView.layer.borderColor = uiColor(0xCBD5E1).cgColor
        cardView.layer.shadowColor = uiColor(0x0F172A).cgColor
        cardView.layer.shadowOpacity = 0.06
        cardView.layer.shadowRadius = 10
        cardView.layer.shadowOffset = CGSize(width: 0, height: 4)

        avatarView.text = "LC"
        avatarView.textAlignment = .center
        avatarView.font = .systemFont(ofSize: 16, weight: .bold)
        avatarView.textColor = .white
        avatarView.backgroundColor = uiColor(0x2563EB)
        avatarView.layer.cornerRadius = 24
        avatarView.clipsToBounds = true

        onlineDot.backgroundColor = uiColor(0x22C55E)
        onlineDot.layer.cornerRadius = 7
        onlineDot.layer.borderWidth = 2
        onlineDot.layer.borderColor = UIColor.white.cgColor

        nameLabel.text = "ViewCompose"
        nameLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        nameLabel.textColor = uiColor(0x0F172A)

        vipBadge.text = "PRO"
        vipBadge.textAlignment = .center
        vipBadge.font = .systemFont(ofSize: 11, weight: .bold)
        vipBadge.textColor = .white
        vipBadge.backgroundColor = uiColor(0xF59E0B)
        vipBadge.layer.cornerRadius = 5
        vipBadge.clipsToBounds = true

        bioLabel.text = "直接把存量 UIView 写进 HStack/VStack/ZStack，通过 view.applyLayout { ... } 驱动，无需 AutoLayout，条件缺席视图自动隐藏。"
        bioLabel.font = .systemFont(ofSize: 14)
        bioLabel.textColor = uiColor(0x334155)
        bioLabel.numberOfLines = 0

        var followConfig = UIButton.Configuration.filled()
        followConfig.title = "关注"
        followConfig.cornerStyle = .capsule
        followConfig.baseBackgroundColor = uiColor(0x0F172A)
        followConfig.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
        followButton.configuration = followConfig
        followButton.addTarget(self, action: #selector(toggleFollow), for: .touchUpInside)

        inputField.borderStyle = .roundedRect
        inputField.placeholder = "真实可交互 UITextField（零 AutoLayout）"
        inputField.font = .systemFont(ofSize: 14)

        noticeLabel.text = "✓ 当前开启 VIP：关闭上方开关后，vipBadge 与本提示将由 applyLayout 自动隐藏"
        noticeLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        noticeLabel.textColor = uiColor(0x1D4ED8)
        noticeLabel.numberOfLines = 0

        var submitConfig = UIButton.Configuration.tinted()
        submitConfig.title = "提交测试"
        submitConfig.cornerStyle = .medium
        submitButton.configuration = submitConfig
        submitButton.addTarget(self, action: #selector(submitTapped), for: .touchUpInside)

        for v in [statusLabel, vipLabel, vipSwitch, compactLabel, compactSwitch, cardView] {
            view.addSubview(v)
        }
        for v in [avatarView, onlineDot, nameLabel, vipBadge, followButton, bioLabel, inputField, noticeLabel, submitButton] {
            cardView.addSubview(v)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        relayoutAll()
    }

    @objc private func relayoutCard() {
        relayoutAll()
    }

    @objc private func toggleFollow() {
        isFollowing.toggle()
        followButton.configuration?.title = isFollowing ? "已关注" : "关注"
        followButton.configuration?.baseBackgroundColor = isFollowing ? uiColor(0x64748B) : uiColor(0x0F172A)
        relayoutAll()
    }

    @objc private func submitTapped() {
        inputField.resignFirstResponder()
        let text = inputField.text?.isEmpty == false ? inputField.text! : "(空)"
        statusLabel.text = "已提交输入：\"\(text)\""
        relayoutAll()
    }

    private func relayoutAll() {
        let safe = view.safeAreaInsets
        let showVIP = vipSwitch.isOn
        let pad: CGFloat = compactSwitch.isOn ? 12 : 18
        let spacing: CGFloat = compactSwitch.isOn ? 8 : 12
        let cardWidth = max(240, view.bounds.width - safe.left - safe.right - 32)

        let start = CFAbsoluteTimeGetCurrent()

        let cardLayout = VStack(spacing: spacing) {
            HStack(spacing: 12, alignment: .center) {
                ZStack(alignment: .bottomTrailing) {
                    avatarView.size(width: 48, height: 48)
                    onlineDot.size(width: 14, height: 14)
                }
                VStack(spacing: 4) {
                    HStack(spacing: 6, alignment: .center) {
                        nameLabel
                        if showVIP {
                            vipBadge.size(width: 38, height: 18)
                        }
                    }
                }
                .weight(1)
                followButton
            }
            HStack {
                bioLabel.weight(1)
            }
            HStack(spacing: 8, alignment: .center) {
                inputField.weight(1).size(height: 36)
                submitButton
            }
            if showVIP {
                HStack {
                    noticeLabel.weight(1)
                }
            }
        }
        .padding(pad)

        let measuredCard = cardLayout.layout(in: .fixed(width: cardWidth))

        view.applyLayout {
            VStack(spacing: 14) {
                HStack(spacing: 10, alignment: .center) {
                    vipLabel
                    vipSwitch
                    Spacer()
                    compactLabel
                    compactSwitch
                }
                HStack {
                    statusLabel.weight(1)
                }
                cardView.size(width: cardWidth, height: measuredCard.frame.height)
            }
            .padding(EdgeInsets(top: safe.top + 14, leading: safe.left + 16, bottom: safe.bottom + 16, trailing: safe.right + 16))
        }

        cardView.applyLayout {
            cardLayout
        }

        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000
        if statusLabel.text?.hasPrefix("已提交") != true {
            statusLabel.text = String(
                format: "卡片: %.0f × %.0f pt  |  VIP: %@  |  耗时: %.3f ms",
                cardView.frame.width, cardView.frame.height, showVIP ? "显示" : "自动隐藏", ms
            )
        }
    }
}
