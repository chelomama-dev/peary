/// Wrapper distinguishing an omitted PATCH field from an explicitly cleared
/// (`null`) field, per `docs/api.md`.
class PatchField<T> {
  const PatchField.absent()
      : isSet = false,
        value = null;

  const PatchField.value(T this.value) : isSet = true;

  final bool isSet;
  final T? value;
}
