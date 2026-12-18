pragma Singleton
import QtQuick

QtObject {
    property int dockReservation: 0

    function dockReservationForEdge(output, edge) {
        return edge === "bottom" ? dockReservation : 0;
    }
}
