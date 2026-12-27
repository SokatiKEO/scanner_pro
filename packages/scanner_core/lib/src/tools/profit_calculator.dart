class ProfitCalculation {
  const ProfitCalculation({
    required this.grossRevenue,
    required this.totalCost,
    required this.platformFees,
    required this.taxAmount,
    required this.netProfit,
    required this.marginPercent,
    required this.roiPercent,
    required this.breakEvenPrice,
  });

  final double grossRevenue;
  final double totalCost;
  final double platformFees;
  final double taxAmount;
  final double netProfit;
  final double marginPercent;
  final double roiPercent;
  final double breakEvenPrice;
}

class ProfitCalculator {
  const ProfitCalculator();

  ProfitCalculation calculate({
    required double unitCost,
    required double sellPrice,
    double shippingCost = 0,
    double platformFeePercent = 0,
    double fixedFee = 0,
    double taxPercent = 0,
    int quantity = 1,
  }) {
    final qty = quantity < 1 ? 1 : quantity;
    final grossRevenue = sellPrice * qty;
    final platformFees = (grossRevenue * (platformFeePercent / 100)) + (fixedFee * qty);
    final taxAmount = grossRevenue * (taxPercent / 100);
    final baseCost = (unitCost + shippingCost) * qty;
    final totalCost = baseCost + platformFees + taxAmount;
    final netProfit = grossRevenue - totalCost;
    final marginPercent = grossRevenue > 0 ? (netProfit / grossRevenue) * 100 : 0.0;
    final roiPercent = baseCost > 0 ? (netProfit / baseCost) * 100 : 0.0;

    final rateFactor = 1 - ((platformFeePercent + taxPercent) / 100);
    final breakEvenPrice = rateFactor > 0
        ? (unitCost + shippingCost + fixedFee) / rateFactor
        : 0.0;

    return ProfitCalculation(
      grossRevenue: grossRevenue,
      totalCost: totalCost,
      platformFees: platformFees,
      taxAmount: taxAmount,
      netProfit: netProfit,
      marginPercent: marginPercent,
      roiPercent: roiPercent,
      breakEvenPrice: breakEvenPrice,
    );
  }
}
