import { ThreadModel } from './thread.model.js';

// Replace only the legacy booking-ID index; all documents and unrelated indexes
// are retained. Build its replacement first so booking uniqueness is continuous.
export async function ensureThreadIndexes() {
  await ThreadModel.init();
  const indexes = await ThreadModel.collection.indexes();
  const replacement = indexes.find(index => index.name === 'bookingId_present_unique');
  if (!replacement?.unique || !replacement.partialFilterExpression) {
    throw new Error('Communication booking uniqueness index is unavailable');
  }
  for (const index of indexes) {
    if (index.unique && !index.partialFilterExpression && !index.sparse &&
        Object.keys(index.key).length === 1 && index.key.bookingId === 1) {
      try { await ThreadModel.collection.dropIndex(index.name); }
      catch (error) { if (error.code !== 27) throw error; }
    }
  }
}
