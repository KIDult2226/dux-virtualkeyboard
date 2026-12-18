import QtQuick

// Offscreen stand-in for Quickshell's non-visual Variants: recreate one
// delegate per model entry and pass modelData as a normal property.
Item {
    id: root

    property var model: []
    property Component delegate: null

    function rebuild() {
        for (let i = root.children.length - 1; i >= 0; --i)
            root.children[i].destroy();
        const entries = root.model || [];
        for (let i = 0; i < entries.length; ++i) {
            if (root.delegate)
                root.delegate.createObject(root, { "modelData": entries[i] });
        }
    }

    onModelChanged: root.rebuild()
    onDelegateChanged: root.rebuild()
    Component.onCompleted: root.rebuild()
}
