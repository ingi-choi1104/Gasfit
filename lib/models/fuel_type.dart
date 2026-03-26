enum FuelType {
  gasoline('B027', '휘발유'),
  diesel('D047', '경유'),
  lpg('K015', 'LPG'),
  premiumGasoline('B034', '고급휘발유');

  final String code;
  final String label;

  const FuelType(this.code, this.label);
}
