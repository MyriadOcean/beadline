import 'dart:math';

/// Drop-in replacement for the unavailable `fast_check` package.
/// Provides `Generator<T>` for property-based testing.

enum CharType { alphanumeric, alpha, numeric }

const _alpha = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
const _alphanumeric = '${_alpha}0123456789';
const _numeric = '0123456789';

class Generator<T> {
  Generator(this._gen);
  final T Function(Random random) _gen;

  T generate(Random random) => _gen(random);

  static Generator<String> string({
    int minLength = 1,
    int maxLength = 20,
    CharType charType = CharType.alphanumeric,
  }) {
    final chars = switch (charType) {
      CharType.alpha => _alpha,
      CharType.numeric => _numeric,
      CharType.alphanumeric => _alphanumeric,
    };
    return Generator<String>((rng) {
      final len = minLength + rng.nextInt(maxLength - minLength + 1);
      return String.fromCharCodes(
        Iterable.generate(len, (_) => chars.codeUnitAt(rng.nextInt(chars.length))),
      );
    });
  }

  static Generator<int> integer({int min = 0, int max = 1000}) {
    return Generator<int>((rng) => min + rng.nextInt(max - min + 1));
  }

  static Generator<bool> boolean() {
    return Generator<bool>((rng) => rng.nextBool());
  }

  static Generator<T> value<T>(T value) {
    return Generator<T>((_) => value);
  }

  static Generator<List<T>> list<T>(
    Generator<T> gen, {
    int minLength = 0,
    int maxLength = 10,
  }) {
    return Generator<List<T>>((rng) {
      final len = minLength + rng.nextInt(maxLength - minLength + 1);
      return List.generate(len, (_) => gen.generate(rng));
    });
  }

  static Generator<A> combine2<A, B, C>(
    Generator<B> a,
    Generator<C> b,
    A Function(B, C) mapper,
  ) {
    return Generator<A>((rng) => mapper(a.generate(rng), b.generate(rng)));
  }

  static Generator<A> combine3<A, B, C, D>(
    Generator<B> a,
    Generator<C> b,
    Generator<D> c,
    A Function(B, C, D) mapper,
  ) {
    return Generator<A>(
      (rng) => mapper(a.generate(rng), b.generate(rng), c.generate(rng)),
    );
  }

  /// Derives a generator by mapping every value of this generator.
  Generator<R> map<R>(R Function(T value) mapper) =>
      Generator<R>((rng) => mapper(generate(rng)));
}

/// Drop-in replacement for `fast_check`'s `check`: runs [body] against
/// [iterations] values drawn from [generator].
///
/// Any [expect] failure inside [body] propagates and fails the enclosing
/// test. The random source is seeded deterministically so a failing run is
/// reproducible across re-runs.
void check<T>(
  Generator<T> generator,
  void Function(T value) body, {
  int iterations = 100,
  int? seed,
}) {
  final random = Random(seed ?? 0xC0FFEE);
  for (var i = 0; i < iterations; i++) {
    body(generator.generate(random));
  }
}

/// Like [check], but awaits an async property body per iteration.
///
/// [check] cannot await: its body's returned Future would be dropped and the
/// iterations would race the test's completion.
Future<void> checkAsync<T>(
  Generator<T> generator,
  Future<void> Function(T value) body, {
  int iterations = 100,
  int? seed,
}) async {
  final random = Random(seed ?? 0xC0FFEE);
  for (var i = 0; i < iterations; i++) {
    await body(generator.generate(random));
  }
}
