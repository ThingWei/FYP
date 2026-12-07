from fastapi import APIRouter

from ..schemas import (
    DocumentFrameRequest,
    DocumentFrameResponse,
    VerificationRequest,
    VerificationResponse,
    ItemVisionRequest,
)
from ..services.adapters import ImageIntelligenceService

router = APIRouter(prefix='/verify', tags=['verification'])
service = ImageIntelligenceService()


@router.get('/item/status')
def item_local_status():
    from ..services.item_verification import runtime_signature
    from ..services.item_local_decision import POLICY, thresholds
    return {'signature': runtime_signature(), 'policyVersion': POLICY, 'thresholds': thresholds()}


@router.post('/document', response_model=VerificationResponse)
def verify_document(request: VerificationRequest):
    return service.verify_document(request)


@router.post('/document-frame', response_model=DocumentFrameResponse)
def verify_document_frame(request: DocumentFrameRequest):
    return service.inspect_document_frame(request)


@router.post('/item', response_model=VerificationResponse)
def verify_item(request: VerificationRequest):
    return service.verify_item(request)


@router.post('/item-vision')
def review_item_vision(request: ItemVisionRequest):
    from ..services.gemini_item_review import review, CONTRACT, MODEL
    if not request.fallback_requested:
        return {'contract': CONTRACT, 'model': MODEL, 'state': 'unavailable', 'reason': 'not_requested',
                'fallbackStatus': 'not_requested', 'providerCalled': False}
    from ..services.item_assessment_cache import lookup
    from ..services.item_verification import runtime_signature
    decision = lookup(request, runtime_signature())
    if decision is None:
        # Direct calls cannot bypass local assessment. Normal Node requests reuse
        # a decision produced by /item for exactly these bytes and model versions.
        local = service.verify_item(VerificationRequest(images=request.images, expected_type='physical',
            expected_category=request.expected_category, expected_subcategory=request.expected_subcategory,
            expected_product_type=request.expected_product_type, expected_condition=request.expected_condition))
        decision = local.extracted_fields.get('localDecision')
    from ..services.item_local_decision import gemini_eligible
    if not gemini_eligible(decision):
        return {'contract': CONTRACT, 'model': MODEL, 'state': 'unavailable', 'reason': 'not_assessed',
                'fallbackStatus': 'not_required' if decision else 'unavailable', 'routing': decision,
                'providerCalled': False}
    return review(request)


@router.get('/item-vision/status')
def item_vision_status():
    from ..services.gemini_item_review import status
    return status()
