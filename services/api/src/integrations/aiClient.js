import axios from 'axios';
import { env } from '../config/env.js';

const client = axios.create({ baseURL: env.aiUrl, timeout: env.aiTimeoutMs });

async function request(path, payload, unavailable, options = {}) {
  try {
    const response = await client.post(path, payload, options);
    return response.data;
  } catch (error) {
    return {
      ...unavailable,
      error: error.response?.data?.detail ?? error.message,
    };
  }
}

const unavailableVerification = (reason) => ({
  accepted: false,
  outcome: 'unavailable',
  confidence: 0,
  labels: [],
  reasons: [reason],
  adapter: 'ai-service-unavailable',
  model_versions: {},
  quality: {},
  ocr_text: '',
  extracted_fields: {},
  risk_indicators: [],
});

export const aiClient = {
  async itemAssessmentStatus() {
    try { return (await client.get('/verify/item/status', { timeout: 2500 })).data; }
    catch { return null; }
  },
  async itemVisionStatus() {
    try {
      const response = await client.get('/verify/item-vision/status', { timeout: 2500 });
      return response.data;
    } catch {
      return { contract: 'renthub-item-vision-v3', unavailable: true };
    }
  },
  reviewItemVision(payload) {
    return request('/verify/item-vision', payload, {
      contract: 'renthub-item-vision-v3', model: 'gemini-3.1-flash-lite', state: 'unavailable', reason: 'provider_unavailable',
    }, { timeout: 75000 });
  },
  async health() {
    try {
      const response = await client.get('/health');
      return {
        ...response.data,
        serviceStatus: response.data.status,
        status: response.data.status === 'ok' ? 'up' : 'degraded',
      };
    } catch (error) {
      return {
        status: 'down',
        error: error.response?.data?.detail ?? error.message,
      };
    }
  },

  async verifyDocument({
    images,
    documentType,
    profileName,
    reviewThreshold,
    minimumAge,
    licenceSource,
  }) {
    if (!images?.length) {
      return unavailableVerification('No stored document bytes were available for analysis');
    }
    return request('/verify/document', {
      images,
      expected_type: documentType,
      profile_name: profileName,
      review_threshold: reviewThreshold,
      minimum_age: minimumAge,
      ...(licenceSource && { licence_source: licenceSource }),
    }, unavailableVerification('AI service could not analyse the identity document'),
    ['mykad', 'driving_licence'].includes(documentType) ? { timeout: Math.max(env.aiTimeoutMs, 90000) } : {});
  },

  inspectDocumentFrame({ contentBase64, contentType, documentType, expectedSide, validateCapture = false, referenceFront, referenceBack }) {
    return request('/verify/document-frame', {
      content_base64: contentBase64,
      content_type: contentType,
      expected_type: documentType,
      expected_side: expectedSide,
      validate_capture: validateCapture,
      ...(referenceFront && { reference_front: referenceFront }),
      ...(referenceBack && { reference_back: referenceBack }),
    }, {
      available: false,
      detected: false,
      ready: false,
      confidence: 0,
      guidance: 'Document detector is unavailable. Use manual capture.',
      quality: {},
      bounding_box: null,
      adapter: 'document-detector-unavailable',
      capture_validation: { status: 'unavailable', accepted: false },
    }, validateCapture ? { timeout: Math.max(env.aiTimeoutMs, 75000) } : {});
  },

  async verifyItem({ images, category, subcategory, condition, listingType, productType }) {
    if (!images?.length) {
      return unavailableVerification('No stored listing-image bytes were available for analysis');
    }
    const result = await request('/verify/item', {
      images,
      expected_category: category,
      expected_subcategory: subcategory,
      expected_condition: condition,
      expected_type: listingType,
      ...(productType && { expected_product_type: productType }),
    }, unavailableVerification('AI service could not analyse the item images'),
    { timeout: Math.max(env.aiTimeoutMs, 45000) });
    if (productType && result?.outcome !== 'unavailable' &&
        (result?.extracted_fields?.productTypeCheckVersion !== 'renthub-item-types-v1' ||
         result?.extracted_fields?.expectedProductType !== productType)) {
      return unavailableVerification('Item-type checks need the current AI service; restart it and retry');
    }
    return result;
  },

  recommendItems(payload) {
    return request('/recommend/items', payload, []);
  },

  recommendPrice(payload) {
    return request('/recommend/price', payload, {
      available: false,
      confidence: 0,
      confidence_label: 'low',
      currency: 'MYR',
      adapter: 'xgboost-v2',
      model_source: 'unavailable',
      explanation: [],
      warnings: ['The AI pricing service is unavailable.'],
      evidence: payload.market_evidence ?? {},
      evaluation: {},
      similar_listing_average: payload.market_evidence?.comparable_active_mean ?? null,
      historical_average: payload.market_evidence?.historical_rental_mean ?? null,
    });
  },
};

