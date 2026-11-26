export function bookedClaimLimit(booking) {
  const deposit = booking?.pricing?.securityDeposit;
  if (typeof deposit !== 'number' || !Number.isFinite(deposit) || deposit <= 0) return 0;
  const amountCents = Math.round(deposit * 100);
  return Number.isSafeInteger(amountCents) && amountCents > 0 ? amountCents / 100 : 0;
}

export function effectiveClaimLimit(claim, booking) {
  const booked = bookedClaimLimit(booking);
  // Legacy pending claims have no snapshot; use their original booking deposit.
  if (claim?.claimLimit == null) return booked;
  return typeof claim.claimLimit === 'number' && Number.isFinite(claim.claimLimit) && claim.claimLimit >= 0
    ? Math.min(booked, claim.claimLimit) : 0;
}
