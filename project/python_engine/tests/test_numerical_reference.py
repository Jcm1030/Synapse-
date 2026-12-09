"""Reference behavior tests for the optional C++ compute engine."""

import math
import unittest

from synapse_engine.numerical_reference import dot_product, vector_statistics


class NumericalReferenceTests(unittest.TestCase):
    def test_vector_statistics_known_values(self):
        result = vector_statistics([1.0, 2.0, 3.0, 4.0])

        self.assertEqual(result.count, 4)
        self.assertEqual(result.minimum, 1.0)
        self.assertEqual(result.maximum, 4.0)
        self.assertEqual(result.mean, 2.5)
        self.assertEqual(result.population_variance, 1.25)

    def test_vector_statistics_single_value(self):
        result = vector_statistics([7.5])

        self.assertEqual(result.mean, 7.5)
        self.assertEqual(result.population_variance, 0.0)

    def test_vector_statistics_rejects_empty_and_non_finite_values(self):
        with self.assertRaises(ValueError):
            vector_statistics([])
        with self.assertRaises(ValueError):
            vector_statistics([1.0, math.inf])

    def test_dot_product_known_values(self):
        self.assertEqual(dot_product([1, 2, 3], [4, 5, 6]), 32.0)

    def test_dot_product_requires_equal_non_empty_vectors(self):
        with self.assertRaises(ValueError):
            dot_product([], [])
        with self.assertRaises(ValueError):
            dot_product([1, 2], [3])

    def test_dot_product_rejects_non_finite_values(self):
        with self.assertRaises(ValueError):
            dot_product([1, math.nan], [2, 3])

    def test_dot_product_detects_multiplication_overflow(self):
        with self.assertRaises(OverflowError):
            dot_product([1e308], [1e308])

    def test_dot_product_detects_accumulation_overflow(self):
        with self.assertRaises(OverflowError):
            dot_product([1e308, 1e308], [1.0, 1.0])

    def test_vector_statistics_detects_intermediate_overflow(self):
        with self.assertRaises(OverflowError):
            vector_statistics([-1e308, 1e308])


if __name__ == "__main__":
    unittest.main()
