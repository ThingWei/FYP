import 'dart:async';

import 'package:http/http.dart' as http;

import 'api_client.dart';

/// Presentation only: the original exception, status and details stay intact.
class UserFacingError {
  const UserFacingError(this.title, this.message);
  final String title;
  final String message;

  static UserFacingError from(Object? error) {
    if (error is TimeoutException || error is http.ClientException) {
      return const UserFacingError('Connection problem',
          'We couldn’t connect to RentHub. Check your connection and try again.');
    }
    if (error is ApiException) {
      final known = <String, String>{
        'CASE_CHANGED':
            'This case changed. Review the latest details before confirming.',
        'DELIVERY_OUT_OF_RANGE':
            'This address is outside the Owner’s delivery range. Choose another address or pickup.',
        'DELIVERY_ROUTING_UNAVAILABLE':
            'The delivery route could not be checked. Try again or choose pickup.',
        'DELIVERY_ROUTE_UNAVAILABLE':
            'No suitable driving route was found. Choose another address or pickup.',
        'DELIVERY_PICKUP_UNAVAILABLE':
            'The Owner needs to confirm the pickup location before delivery can be priced.',
        'DELIVERY_QUOTE_CHANGED':
            'Delivery details changed or the quote expired. Check the fee again.',
        'DELIVERY_NOT_AVAILABLE': 'Delivery is not offered for this item.',
        'DELIVERY_ROUTING_BUSY':
            'Delivery lookup is busy. Please try again shortly.',
        'CLAIM_NOT_COVERED':
            'Damage waiver was not selected for this booking. Check the case for damage or deposit decisions.',
        'DAMAGE_WAIVER_UNAVAILABLE':
            'Damage waiver is no longer offered for this item. Reopen the listing and review the charges.',
        'CLAIM_EXISTS':
            'A damage-waiver claim already exists for this rental. Open the case to see its status.',
        'CLAIM_LIMIT_EXCEEDED':
            'The amount exceeds the booked security deposit. Refresh the case and enter an amount within the limit.',
        'CLAIM_LIMIT_UNAVAILABLE':
            'A positive booked security deposit is required for a monetary claim.',
        'CLAIM_NOT_AVAILABLE':
            'Damage-waiver claims apply only to physical-item rentals.',
        'CLAIM_CLOSED':
            'This claim already has a decision. Refresh the case to see the outcome.',
        'LISTING_HAS_OPEN_BOOKINGS':
            'Finish open bookings and resolve outstanding rentals or cases before deleting this listing.',
        'LISTING_DELETED':
            'This listing has been deleted. Refresh your listings.',
        'APPOINTMENT_TIMES_REQUIRED':
            'Choose pickup and return appointment times before continuing.',
        'PRIVATE_REVIEW_PHOTO_REQUIRED':
            'Choose your own photo using the correct private document field, then try again.',
        'STALE_LISTING_REVIEW':
            'This listing changed. Refresh its details and review the current document before deciding.',
        'INVALID_APPOINTMENT_TIMES':
            'For a same-day rental, choose a return time later than pickup.',
        'VEHICLE_GRANT_REQUIRED':
            'Add the vehicle registration document before submitting. Existing pending listings need a corrected submission before approval.',
        'VEHICLE_CATEGORY_REQUIRED':
            'Choose a specific vehicle category before submitting or approving.',
        'VEHICLE_GRANT_REVIEW_REQUIRED':
            'Review the registration photo and confirm the review before approving.',
        'MYKAD_HOLDER_PHOTO_REQUIRED':
            'Add a photo of you holding your MyKad. An older pending submission needs resubmission with this photo.',
        'MYKAD_HOLDER_REVIEW_REQUIRED':
            'Review the holder photo and confirm the review before approving.',
        'OVERDUE_RETURN_REQUIRED':
            'Return your overdue item before making another booking. You can still message the Owner, submit your return or report an issue.',
        'DISPUTE_WINDOW_CLOSED':
            'This rental is complete, so a new dispute can no longer be opened.',
        'DISPUTE_CATEGORY_UNAVAILABLE':
            'This reason is unavailable at the current rental stage. Choose another reason.',
        'APPOINTMENT_TIME_PASSED':
            'This time has passed. Choose a later appointment time.',
        'SERVICE_START_TOO_EARLY':
            'Wait until the booked start time before starting this service.',
        'DUPLICATE_SAVED_PLACE': 'This place is already saved.',
        'PAYMENT_WINDOW_EXPIRED':
            'Your 10-minute payment window has expired. No payment was taken. Choose dates again to start a new checkout.',
        'HANDOVER_TOO_EARLY':
            'Wait until the booked start date before handing over or confirming receipt of the item.',
        'HANDOVER_WINDOW_CLOSED':
            'The booked dates have ended. This handover needs review; report an issue or contact support.',
        'CONDITION_PHOTOS_REQUIRED':
            'Add clear, separate photos showing the item condition. PDF files cannot be used as condition photos.',
        'LISTING_PHOTO_TOO_LARGE':
            'Choose listing photos that are 10 MB or smaller.',
        'DUPLICATE_PENDING_BOOKING':
            'You already have a request for this listing at overlapping dates or times. Open it in Bookings to continue.',
        'BOOKING_REQUEST_IN_PROGRESS':
            'Your request is still processing. Check Bookings before trying again.',
        'COMMUNICATION_BLOCKED':
            'Messaging is unavailable between these accounts.',
        'RECIPIENT_UNAVAILABLE':
            'This user is currently unavailable for messages.',
        'THREAD_CLOSED': 'This conversation is closed.',
        'MAPS_UNAVAILABLE':
            'Location search is unavailable. Try again or enter your listing location manually.',
        'MAPS_BUSY':
            'Location search is busy. Wait a moment, then press Search again.',
        'PRICE_SOURCE_REVIEW_REQUIRED':
            'This source needs a one-time access review by a maintainer before it can be enabled.',
        'PRICE_SOURCE_PARSER_UNAVAILABLE':
            'No supported rental quotes were found. Keep this source disabled until its format is checked.',
        'PRICE_SOURCE_BUSY_OR_DISABLED':
            'This source is already updating or is disabled. Refresh its status before trying again.',
        'PRICE_SOURCE_UNAVAILABLE':
            'This source could not be checked. Existing references have been kept.',
        'KYC_REQUIRED':
            'Verify your MyKad before renting or publishing a listing.',
        'MYKAD_REQUIRED':
            'Verify your MyKad before renting or publishing a listing.',
        'IDENTITY_VERIFICATION_REQUIRED':
            'Verify your identity before continuing.',
        'MYKAD_ALREADY_LINKED':
            'This MyKad is already linked to another account. Use your existing account or contact support.',
        'IDENTITY_BINDING_NOT_CONFIGURED':
            'MyKad account linking is not ready. Please contact support and try again later.',
        'IDENTITY_BINDING_INDEX_MISSING':
            'MyKad account linking is not ready. Please contact support and try again later.',
        'IDENTITY_BINDING_KEY_MISMATCH':
            'MyKad account linking needs maintenance. Please contact support.',
        'IDENTITY_BINDING_ATTEMPT_INVALID':
            'Please resubmit both sides of your MyKad before review.',
        'IDENTITY_BINDING_CHANGE_FORBIDDEN':
            'This account already has a linked identity. Contact support for help.',
        'STALE_VERIFICATION_ATTEMPT':
            'This submission has changed. Refresh and review the latest attempt.',
        'ITEM_IMAGES_REQUIRED':
            'Add at least three clear photos of the item before submitting.',
        'ITEM_VERIFICATION_REQUIRED':
            'Your item photos need review before this listing can be published.',
        'DRIVING_ELIGIBILITY_REQUIRED':
            'Submit your driving licence for review before renting a vehicle.',
        'DRIVING_EVIDENCE_FAILED':
            'This licence needs a clearer image or renewed evidence before approval.',
        'DRIVING_IDENTITY_MISMATCH':
            'The licence holder does not match your verified MyKad. Upload your own licence.',
        'DRIVING_ELIGIBILITY_EXPIRED':
            'Update your driving licence verification before renting this vehicle.',
        'DRIVING_ELIGIBILITY_REVIEW_REQUIRED':
            'Your driving licence needs another review before renting this vehicle.',
        'DRIVING_LICENCE_CLASS_REQUIRED':
            'Your approved driving licence does not cover this vehicle’s required class.',
        'UNSUPPORTED_FILE': 'Choose a JPEG, PNG, WebP or supported PDF file.',
        'IMAGE_REQUIRED': 'Choose a JPEG, PNG or WebP photo for this upload.',
        'INVALID_CREDENTIALS': 'The email or password is incorrect.',
        'INVALID_PHOTO':
            'This image cannot be previewed. Choose another photo.',
        'INVALID_RESET_CODE':
            'This reset code is invalid or has expired. Request a new code.',
        'ACCOUNT_RESTRICTED':
            'This account is restricted. Contact support for help.',
        'ACCOUNT_HAS_OPEN_OBLIGATIONS':
            'Finish your ongoing rentals and payments before closing your account.',
        'EMAIL_DELIVERY_FAILED':
            'We couldn’t send the email. Please try again later.',
        'EMAIL_NOT_CONFIGURED':
            'Email is temporarily unavailable. Please try again later.',
        'CATALOG_UNAVAILABLE':
            'Product search is temporarily unavailable. Try again or enter the product manually.',
        'EXTENSION_PAYMENT_REQUIRED':
            'The renter needs to complete payment for these extra days before Owner approval.',
        'EXTENSION_CHANGED':
            'The extra-day request changed. Refresh and review the current dates and price.',
        'INVALID_EXTENSION_STATE':
            'This extra-day request is no longer payable. Refresh your rental and request a new quote.',
        'EXTENSION_RATE_UNAVAILABLE':
            'The original rate is unavailable for this older extended rental. Contact support for help.',
        'SETTLEMENT_REVIEW_REQUIRED':
            'Some money has already been returned or paid out. An administrator needs to review the remaining balance before settlement.',
        'RECOVERY_REQUIRED':
            'This action needs a payment-record review. Please contact support before trying again.',
        'HANDOVER_CANCELLATION_BLOCKED':
            'The Owner has submitted handover evidence. Report an issue instead of cancelling this booking.',
        'HANDOVER_CHANGED':
            'The handover record changed. Open the latest record before confirming.',
        'HANDOVER_ALREADY_SUBMITTED':
            'This handover record has already been submitted and cannot be edited. Report an issue if something is incorrect.',
        'HANDOVER_PROCESSING':
            'Receipt confirmation is processing. Check the latest status before trying again.',
        'INVALID_REFUND':
            'This amount exceeds the refundable money still held. Refresh the balance before continuing.',
      };
      if (known.containsKey(error.code)) {
        return UserFacingError('Unable to continue', known[error.code]!);
      }
      if (error.status == 401) {
        return const UserFacingError('Please sign in again',
            'Your session has expired. Sign in again to continue.');
      }
      if (error.status == 403) {
        return const UserFacingError('Access restricted',
            'Your account cannot perform this action. Check your account status or contact support.');
      }
      if (error.status == 429) {
        return const UserFacingError('Please wait',
            'There have been too many attempts. Wait a moment and try again.');
      }
      if (error.status == 413) {
        final maximum =
            error.details is Map ? (error.details as Map)['maxBytes'] : null;
        if (maximum is num &&
            maximum.isFinite &&
            maximum >= 1024 &&
            maximum <= 100 * 1024 * 1024) {
          final mb = maximum / (1024 * 1024);
          final limit = mb == mb.roundToDouble()
              ? mb.toInt().toString()
              : mb.toStringAsFixed(1);
          return UserFacingError('File too large',
              'Choose a photo smaller than $limit MB. Your selected documents are kept.');
        }
        return const UserFacingError(
            'File too large', 'Choose a smaller file and try again.');
      }
      if (error.status == 409) {
        return const UserFacingError('Something has changed',
            'This action conflicts with an existing record. Refresh and check before trying again.');
      }
      if (error.status == 400 || error.status == 422) {
        final labels = <String, String>{
          'email': 'Email',
          'password': 'Password',
          'displayName': 'Name',
          'phone': 'Phone number',
          'contactNumber': 'Phone number',
          'dailyPrice': 'Daily price',
          'securityDeposit': 'Deposit',
          'itemAgeYears': 'Item age',
          'rentalDurationDays': 'Rental length',
          'title': 'Title',
          'description': 'Description',
          'brand': 'Brand',
          'productModel': 'Model',
          'location': 'Location',
          'postcode': 'Postcode',
          'code': 'Reset code',
          'startDate': 'Start date',
          'endDate': 'End date',
        };
        final details = error.details;
        final fields = details is List
            ? details
                .whereType<Map>()
                .map((item) => labels[item['field']])
                .whereType<String>()
                .toSet()
            : <String>{};
        return UserFacingError(
            'Check your details',
            fields.isEmpty
                ? 'Some details are invalid. Check the form and try again.'
                : 'Please check: ${fields.join(', ')}.');
      }
      if (error.status >= 500) {
        return const UserFacingError('Temporarily unavailable',
            'RentHub couldn’t complete this request. Please try again later.');
      }
      if (error.status == 404) {
        return const UserFacingError('Not available',
            'This information is no longer available. Refresh and try again.');
      }
    }
    // Some platform/auth SDK failures are not HTTP exceptions. Classify only;
    // never forward their text (which may contain URLs or credentials).
    final text = error.toString().toLowerCase();
    if (text.contains('socketexception') || text.contains('network_error')) {
      return const UserFacingError('Connection problem',
          'We couldn’t connect to RentHub. Check your connection and try again.');
    }
    if (text.contains('cancelled') || text.contains('canceled')) {
      return const UserFacingError('Sign-in cancelled',
          'Sign-in was cancelled. You can try again when you’re ready.');
    }
    return const UserFacingError(
        'Unable to continue', 'Something went wrong. Please try again.');
  }
}

String friendlyError(Object? error) => UserFacingError.from(error).message;
