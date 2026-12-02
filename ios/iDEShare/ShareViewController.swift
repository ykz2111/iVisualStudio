import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let saveButton = UIButton(configuration: .filled())
    private let cancelButton = UIButton(configuration: .plain())
    private var provider: NSItemProvider?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        titleLabel.text = "Share to iVisualStudio"
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        detailLabel.font = .preferredFont(forTextStyle: .body)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.numberOfLines = 0
        detailLabel.textColor = .secondaryLabel
        saveButton.setTitle("Save to inbox", for: .normal)
        saveButton.addTarget(self, action: #selector(save), for: .touchUpInside)
        cancelButton.setTitle("Cancel", for: .normal)
        cancelButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)

        let scroll = UIScrollView()
        let content = UIStackView(arrangedSubviews: [titleLabel, detailLabel, saveButton, cancelButton])
        content.axis = .vertical
        content.spacing = 12
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(content)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
            saveButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])

        let attachments = extensionContext?.inputItems
            .compactMap { $0 as? NSExtensionItem }
            .flatMap { $0.attachments ?? [] } ?? []
        if attachments.count == 1, let attachment = attachments.first {
            provider = attachment
            detailLabel.text = "Save one UTF-8 file of up to 400 KB, then open iVisualStudio to choose its workspace."
        } else {
            detailLabel.text = ShareInbox.Failure.notFile.localizedDescription
            saveButton.isEnabled = false
        }
    }

    @objc private func save() {
        guard let provider else { return }
        saveButton.isEnabled = false
        cancelButton.isEnabled = false
        let complete: (URL?, Error?) -> Void = { [weak self] url, error in
            let result = Result {
                if let error { throw error }
                guard let url else { throw ShareInbox.Failure.notFile }
                // The system can remove a provider's temporary file as soon
                // as this callback returns, so copy it before returning.
                try ShareInbox.enqueue(fileURL: url, suggestedName: provider.suggestedName)
            }
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.extensionContext?.completeRequest(returningItems: nil)
                case .failure(let error):
                    self?.detailLabel.text = error.localizedDescription
                    self?.cancelButton.isEnabled = true
                    self?.saveButton.isEnabled = true
                }
            }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                complete(item as? URL, error)
            }
        } else if let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .data) == true }) {
            provider.loadFileRepresentation(forTypeIdentifier: type, completionHandler: complete)
        } else {
            complete(nil, ShareInbox.Failure.notFile)
        }
    }

    @objc private func cancel() {
        extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
    }
}
