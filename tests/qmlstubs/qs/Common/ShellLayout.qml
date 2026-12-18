pragma Singleton
import QtQuick

QtObject {
    property int bottomReservation: 0

    function edge(screen, side) {
        return side === "bottom" ? { reservation: bottomReservation } : { reservation: 0 };
    }
}
