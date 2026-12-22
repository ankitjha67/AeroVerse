enum Region { india, unitedStates, europeanUnion, other }

enum Transport { bleGatt, wifiLocal, wifiAware, nearbyConnections, infrared, none }

class RadioPolicy {
  RadioPolicy({
    this.region = Region.india,
    bool userConfirmedCarrierPermit = false,
    bool osRadioEnabled = false,
    this.crewPermission = true,
    this.airplaneMode = false,
  }) {
    if (userConfirmedCarrierPermit) {
      _carrierConfirmed.add(Transport.bleGatt);
    }
    if (osRadioEnabled) {
      _osEnabled.add(Transport.bleGatt);
    }
  }

  Region region;
  final Set<Transport> _carrierConfirmed = <Transport>{};
  final Set<Transport> _osEnabled = <Transport>{};
  bool crewPermission;
  bool airplaneMode;

  bool get userConfirmedCarrierPermit => carrierConfirmed(Transport.bleGatt);
  set userConfirmedCarrierPermit(bool value) => confirmCarrier(Transport.bleGatt, value);

  bool get osRadioEnabled => osEnabled(Transport.bleGatt);
  set osRadioEnabled(bool value) => setOsEnabled(Transport.bleGatt, value);

  void confirmCarrier(Transport transport, bool value) {
    if (value) {
      _carrierConfirmed.add(transport);
    } else {
      _carrierConfirmed.remove(transport);
    }
  }

  bool carrierConfirmed(Transport transport) => _carrierConfirmed.contains(transport);

  void setOsEnabled(Transport transport, bool value) {
    if (value) {
      _osEnabled.add(transport);
    } else {
      _osEnabled.remove(transport);
    }
  }

  bool osEnabled(Transport transport) => _osEnabled.contains(transport);

  void clearCarrierConfirmations() {
    _carrierConfirmed.clear();
  }

  void selectRegion(Region next) {
    region = next;
    clearCarrierConfirmations();
  }

  /// Returns null when the transport is allowed. Otherwise a denial reason.
  String? denyReason(Transport transport) {
    if (transport == Transport.none) {
      return null;
    }
    if (airplaneMode && !crewPermission) {
      return 'Transport denied';
    }
    if (!carrierConfirmed(transport)) {
      return 'Transport denied';
    }
    if (!osEnabled(transport)) {
      return 'Transport denied';
    }
    if (!crewPermission) {
      return 'Transport denied';
    }
    if (transport == Transport.nearbyConnections) {
      return 'Transport not permitted';
    }
    switch (region) {
      case Region.india:
        if (transport == Transport.bleGatt ||
            transport == Transport.wifiLocal ||
            transport == Transport.wifiAware ||
            transport == Transport.infrared) {
          return null;
        }
        return 'Transport not permitted';
      case Region.unitedStates:
        if (transport == Transport.bleGatt || transport == Transport.wifiLocal) {
          return null;
        }
        return 'Transport not permitted';
      case Region.europeanUnion:
        if (transport == Transport.bleGatt ||
            transport == Transport.wifiLocal ||
            transport == Transport.wifiAware ||
            transport == Transport.infrared) {
          return null;
        }
        return 'Transport not permitted';
      case Region.other:
        return 'Transport not permitted';
    }
  }

  bool allows(Transport transport) => denyReason(transport) == null;

  bool discoveryAllowed({required int? ageYears, required bool stranger}) {
    if (!allows(Transport.bleGatt) || !crewPermission) {
      return false;
    }
    if (stranger && (ageYears == null || ageYears < 18)) {
      return false;
    }
    return true;
  }
}
