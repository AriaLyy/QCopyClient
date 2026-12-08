//
//  TrayMenu.swift
//  tray_manager
//
//  Created by Lijy91 on 2022/5/8.
//

import AppKit

public class TrayMenu: NSMenu, NSMenuDelegate {
    public var onMenuItemClick:((NSMenuItem) -> Void)?

    public override init(title: String) {
        super.init(title: title)
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
    }

    // qcopy patch (vendored, see README-QCOPY.md): menu_base serializes an
    // optional "icon" string; QCopy passes "#RRGGBB" to request a colored
    // status dot on the tray menu's status row. NSMenu has no per-item text
    // color, so the dot glyph + label render as an attributed title with the
    // leading glyph run tinted (labelColor keeps the text theme-correct, and
    // an enabled item is not auto-dimmed).
    private static func qcopyDotAttributedTitle(label: String, dotHex: String) -> NSAttributedString? {
        let chars = dotHex.dropFirst()
        guard dotHex.hasPrefix("#"), chars.count == 6,
              let value = UInt64(chars, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        let dotColor = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)

        // The colored dot run replaces the label's leading glyph.
        var text = label
        if text.hasPrefix("\u{25CF}") { text = String(text.dropFirst()) }
        while text.hasPrefix(" ") { text.removeFirst() }

        let font = NSFont.menuFont(ofSize: 0)
        let dot = NSMutableAttributedString(
            string: "\u{25CF} ",
            attributes: [.font: font, .foregroundColor: dotColor])
        dot.append(NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
        return dot
    }

    public init(_ args: [String: Any]) {
        super.init(title: "")
        
        let items: [NSDictionary] = args["items"] as! [NSDictionary];
        for item in items {
            let menuItem: NSMenuItem
            
            let itemDict = item as! [String: Any]
            let id: Int = itemDict["id"] as! Int
            let type: String = itemDict["type"] as! String
            let icon: String? = itemDict["icon"] as? String
            let label: String = itemDict["label"] as? String ?? ""
            let toolTip: String = itemDict["toolTip"] as? String ?? ""
            let checked: Bool? = itemDict["checked"] as? Bool
            let disabled: Bool = itemDict["disabled"] as? Bool ?? true
            
            if (type == "separator") {
                menuItem = NSMenuItem.separator()
            } else {
                menuItem = NSMenuItem()
            }
            
            menuItem.tag = id
            // qcopy patch: "#RRGGBB" renders the dot glyph in that color;
            // anything else keeps the plain title.
            if let hex = icon,
               let attributed = TrayMenu.qcopyDotAttributedTitle(label: label, dotHex: hex) {
                menuItem.attributedTitle = attributed
            } else {
                menuItem.title = label
            }
            menuItem.toolTip = toolTip
            menuItem.isEnabled = !disabled
            menuItem.action = !disabled ? #selector(statusItemMenuButtonClicked) : nil
            menuItem.target = self
            
            switch (type) {
            case "separator":
                break
            case "submenu":
                if let submenuDict = itemDict["submenu"] as? NSDictionary {
                    let submenu = TrayMenu(submenuDict as! [String : Any])
                    submenu.onMenuItemClick = { [weak self] (menuItem: NSMenuItem) in
                        guard let strongSelf = self else { return }
                        strongSelf.statusItemMenuButtonClicked(menuItem)
                    }
                    self.setSubmenu(submenu, for: menuItem)
                }
                break
            case "checkbox":
                if (checked == nil) {
                    menuItem.state = .mixed
                } else {
                    menuItem.state = checked! ? .on : .off
                }
                break
            default:
                break
            }
            self.addItem(menuItem)
        }
        self.delegate = self
    }
    
    @objc func statusItemMenuButtonClicked(_ sender: Any?) {
        if (sender is NSMenuItem && onMenuItemClick != nil) {
            let menuItem = sender as! NSMenuItem
            self.onMenuItemClick!(menuItem)
        }
    }
    
    // NSMenuDelegate
    
    public func menuDidClose(_ menu: NSMenu) {
        
    }
}
