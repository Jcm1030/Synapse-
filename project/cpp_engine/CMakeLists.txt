cmake_minimum_required(VERSION 3.18)
project(synapse_compute LANGUAGES CXX)

add_library(synapse_compute SHARED
    src/synapse_compute.cpp
)

target_include_directories(synapse_compute
    PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/include
)

target_compile_features(synapse_compute PUBLIC cxx_std_17)

# Keep implementation symbols private while explicitly exporting the stable C ABI.
set_target_properties(synapse_compute PROPERTIES
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINES_HIDDEN YES
)
target_compile_definitions(synapse_compute PRIVATE SYNAPSE_COMPUTE_BUILD=1)

if(ANDROID)
    target_compile_definitions(synapse_compute PRIVATE SYNAPSE_ANDROID_NATIVE=1)
endif()

option(SYNAPSE_BUILD_CONTRACT_TESTS
    "Build the standalone C ABI contract test executable" OFF
)

if(SYNAPSE_BUILD_CONTRACT_TESTS)
    enable_testing()
    add_executable(synapse_compute_contract_test
        tests/synapse_compute_contract_test.cpp
    )
    target_link_libraries(synapse_compute_contract_test PRIVATE synapse_compute)
    add_test(
        NAME synapse_compute_contract
        COMMAND synapse_compute_contract_test
    )
endif()
