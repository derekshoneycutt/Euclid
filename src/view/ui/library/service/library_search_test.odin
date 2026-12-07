package libraryservice

import bridge_animation "../../../../bridge/animation"

import bridgemodel "../../../../bridge/model"
import bridge "../../../../bridge/host"
import evidence_session "../../../../evidence/session"
import evidence_trace "../../../../evidence/trace"
import files "../../../../files"
import viewcontent "../../../content"
import uuid "core:encoding/uuid"
import os "core:os"
import filepath "core:path/filepath"
import testing "core:testing"
import time "core:time"
import viewmodel "../../model"
import core "../../../../core"

Library_Search_Quality_Fixture :: struct {
    query: string,
    expected_id: string,
    display_name: string,
}

LIBRARY_SEARCH_QUALITY_FIXTURES :: [?]Library_Search_Quality_Fixture{
    {
        query = "draw circle",
        expected_id = "4d9de8df-9439-523a-957e-99439f5ad927",
        display_name = "Draw a Circle",
    },
    {
        query = "constant radius equidistant points",
        expected_id = "5eae70a6-d48e-4b85-9fe3-db3b2e82cb3b",
        display_name = "Circle",
    },
    {
        query = "ellipse two foci constant distance sum",
        expected_id = "9836d89f-5b15-45b6-be0a-92c2e61c541c",
        display_name = "Ellipse",
    },
    {
        query = "curtate cycloid point inside rolling circle smooth",
        expected_id = "0a8ada74-d72a-403d-a065-2269c72dfd4b",
        display_name = "Curtate Cycloid",
    },
    {
        query = "cardioid heart-shaped curve equal rolling circles",
        expected_id = "bad550b7-54c6-40df-adf1-c19e2e88fe25",
        display_name = "Cardioid",
    },
    {
        query = "11 cusps 2 cycles rational hypocycloid",
        expected_id = "d6fcda98-5195-457d-8154-939930ec00c5",
        display_name = "11⁄2-Hypocycloid",
    },
    {
        query = "nephroid two-cusped epicycloid kidney-shaped curve",
        expected_id = "5cea3464-3e41-444d-a326-2fbd9b20de7e",
        display_name = "Nephroid",
    },
    {
        query = "two-element group reflection symmetry",
        expected_id = "de580f25-1901-50de-84b3-3d7966a8bfd4",
        display_name = "ℤ₂",
    },
    {
        query = "cyclic group equal-step rotations",
        expected_id = "36baf769-897f-5e3d-8e7f-a5f7dd605dd7",
        display_name = "Cₙ",
    },
    {
        query = "abelian commutative group order does not matter",
        expected_id = "ab55384b-ed8e-5a51-b367-4ea2b4fbd9fb",
        display_name = "Abelian",
    },
    {
        query = "conjunction both conditions set intersection",
        expected_id = "8785c9e6-53e9-4433-b1ae-7e18cef22c88",
        display_name = "And",
    },
    {
        query = "bounded negation set difference lune region",
        expected_id = "9f6972f7-949b-4290-bfda-11dcbfcab409",
        display_name = "Not",
    },
    {
        query = "all sides unequal proclus",
        expected_id = "fc8d5e5e-3135-53aa-8e4e-4021f78443d4",
        display_name = "Scalene Triangle",
    },
    {
        query = "twenty three definitions points lines angles",
        expected_id = "17ec8ed8-e961-51fc-8025-4bb16ad8a10b",
        display_name = "Definitions",
    },
    {
        query = "whole greater than part equality",
        expected_id = "ff723537-4f80-528f-a762-39fdc8a5034a",
        display_name = "Common Notions",
    },
    {
        query = "transversal interior angles meet",
        expected_id = "4d98d3cf-e73a-5e6e-9e1d-6fa1141934e6",
        display_name = "Non-Parallel Lines",
    },
    {
        query = "breadthless length no width",
        expected_id = "168548ed-ed4a-5d8b-8ac6-fb573f5637cd",
        display_name = "Line",
    },
    {
        query = "surface boundaries are lines",
        expected_id = "b2f240b3-12c1-5908-a7fb-4a0315929980",
        display_name = "Surface Extremities",
    },
    {
        query = "inclination two lines rectilinear",
        expected_id = "18a9886f-a127-549d-8863-6deb86858661",
        display_name = "Plane Angle",
    },
    {
        query = "greater than right angle wide",
        expected_id = "142a4b16-0a1f-58f5-8599-823b8d3d2821",
        display_name = "Obtuse Angle",
    },
    {
        query = "contained by several boundaries",
        expected_id = "cc73ce96-0e8a-576c-9b2e-daa3b559c9ff",
        display_name = "Figure",
    },
    {
        query = "straight line through center bisects circle",
        expected_id = "b2472007-9bab-592b-a891-8b9c97d86539",
        display_name = "Diameter",
    },
    {
        query = "more than four straight lines",
        expected_id = "157804cd-7a32-525d-90bd-88d2f76d4f03",
        display_name = "Multilateral Rectilineal Figures",
    },
    {
        query = "two sides alone equal",
        expected_id = "a2a8bc49-a232-52db-baa2-cdc0fa377ae8",
        display_name = "Isosceles Triangle",
    },
    {
        query = "three angles acute",
        expected_id = "fc2794f8-dbac-52a1-89e6-865e76d23cf4",
        display_name = "Acute-Angled Triangle",
    },
    {
        query = "opposite sides angles equal neither equilateral right angled",
        expected_id = "f82efede-34ea-5ffe-8f34-ab6ae17f1860",
        display_name = "Rhomboid",
    },
    {
        query = "same plane indefinitely never meet",
        expected_id = "51608ec9-487a-53f9-ba14-72c1f1750756",
        display_name = "Parallel Straight Lines",
    },
    {
        query = "place at given point equal straight line",
        expected_id = "81464bfd-ae0f-5763-8617-c3846f692c33",
        display_name = "Proposition II",
    },
    {
        query = "connection order parallels congruence continuity",
        expected_id = "df6fe312-a86c-5489-96b5-39729053df0d",
        display_name = "1. The Five Groups of Axioms, §1",
    },
    {
        query = "betweenness sequence points linear",
        expected_id = "ccb3afdf-4679-5dc7-9815-a7c3263d01b1",
        display_name = "§3 Group II: Axioms of Order",
    },
    {
        query = "Archimedean continuity completeness",
        expected_id = "2e0a8725-94ef-5c51-93df-f35356806483",
        display_name = "§8 Group V: Axiom of Continuity",
    },
    {
        query = "two line three plane four space points",
        expected_id = "8c128636-9d9f-508f-9243-4ddbeb93eead",
        display_name = "Axiom I,7",
    },
    {
        query = "point between and beyond endpoint",
        expected_id = "9fd5d1e9-dcbb-530b-a99d-8b891f8e0746",
        display_name = "Axiom II,2",
    },
    {
        query = "coplanar line crosses triangle side",
        expected_id = "df459efe-fb15-5bde-898c-abf676cfa170",
        display_name = "Axiom II,5",
    },
    {
        query = "exactly one parallel through outside point",
        expected_id = "6fe08874-492a-50e6-a69c-b993b39369d0",
        display_name = "Axiom III",
    },
    {
        query = "lay off angle chosen half ray",
        expected_id = "de9f30ff-7cd4-5eaa-bfe4-ecd5c1c4de9a",
        display_name = "Axiom IV,4",
    },
    {
        query = "no points lines planes added five groups",
        expected_id = "b47188c2-2829-5320-82c1-caf2666314b2",
        display_name = "Axiom of Completeness",
    },
    {
        query = "same or different sides straight line plane",
        expected_id = "fdc6cded-a63f-5b19-ad63-8876317366ce",
        display_name = "Definition: Side of Line",
    },
    {
        query = "supplementary vertical right angles",
        expected_id = "b3709506-caed-5801-8ebf-29ff50c1f6ef",
        display_name = "Definition: Supplementary Angles",
    },
    {
        query = "finite point set one-to-one segments angles",
        expected_id = "71d6cce5-385d-57d5-bbcd-209393b3ca15",
        display_name = "Definition: Figure",
    },
    {
        query = "line outside point exactly one plane",
        expected_id = "ce75fdec-5412-5be8-a15e-a638bdab2c41",
        display_name = "Theorem 2",
    },
    {
        query = "unlimited points between straight line",
        expected_id = "d119466f-cf6b-569a-8228-f5e21b753b74",
        display_name = "Theorem 3",
    },
    {
        query = "simple polygon interior exterior crosses boundary",
        expected_id = "88d5a96a-0b6e-5833-9fb6-25b7f0ff4b7b",
        display_name = "Theorem 6",
    },
    {
        query = "two sides included angle triangle congruent",
        expected_id = "0b80bb83-049d-5385-a481-326c27126f49",
        display_name = "Theorem 10",
    },
    {
        query = "supplements of congruent angles congruent",
        expected_id = "94255381-8250-5e52-8b42-df5d5fb68af6",
        display_name = "Theorem 12",
    },
    {
        query = "interior half ray matching subangles",
        expected_id = "a156d843-ed14-5a5e-b311-7cf82957295c",
        display_name = "Theorem 13",
    },
    {
        query = "three corresponding sides triangle congruent",
        expected_id = "ad0416c5-2429-5ae3-8143-2594a6aca758",
        display_name = "Theorem 16",
    },
    {
        query = "four noncoplanar points congruence without parallels",
        expected_id = "db80657d-3c76-554e-9bec-b193cc6dcdbf",
        display_name = "Theorem 18",
    },
    {
        query = "triangle angles sum two right angles",
        expected_id = "f093e4fb-8651-5385-8837-60c25cccebc3",
        display_name = "Theorem 20",
    },
}

// search_test_document_key builds one canonical built-in result identity.
search_test_document_key :: proc(text: string) -> viewcontent.Search_Document_Key {
    result: viewcontent.Search_Document_Key = {
        source_namespace = .Builtin,
    }
    copy(result.document_id.bytes[:], text)
    return result
}

// library_search_quality_fixture_matches checks one natural query against the packaged corpus.
library_search_quality_fixture_matches :: proc(
    t: ^testing.T, service: ^viewcontent.Content_Service,
    registry: ^bridgemodel.Euclid_Julia_Interface,
    fixture: Library_Search_Quality_Fixture, generation: u64) {
    stable_id, read_error := uuid.read(fixture.expected_id)
    testing.expect(t, read_error == .None)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.julia_interface = registry
    search := &state^.ui_runtime.library.search
    defer viewmodel.library_search_destroy(search)
    copy(search^.query[:], fixture.query)
    search^.query_length = len(fixture.query)
    search^.generation = generation
    search^.query_dirty = true
    search^.debounce_remaining_seconds = 0.175

    for _ in 0..<1000 {
        service_library_search(state, service, 0.016)
        if search^.active {
           break
        }
        time.sleep(time.Millisecond)
    }
    testing.expect(t, search^.active)
    testing.expect(t, search^.total_match_count > 0)
    testing.expect(t, search^.visible_id_count > 0)
    matched_node_is_visible := false
    for index in 0..<search^.visible_id_count {
        matched_node_is_visible = matched_node_is_visible ||
            search^.visible_ids[index] == stable_id
    }
    testing.expect(t, matched_node_is_visible)
}

// Verify a current result derives ancestors without mutating stored expansion.
@(test)
library_search_commit_derives_visible_ancestry :: proc(t: ^testing.T) {
    leaf_id, _ := uuid.read("22222222-2222-4222-8222-222222222222")
    nodes := make([]bridgemodel.Euclid_Julia_Animation_Interface, 600,
        context.allocator)
    defer delete(nodes, context.allocator)
    for index in 0..<len(nodes) {
        nodes[index].stable_id[0] = u8(index & 0xff)
        nodes[index].stable_id[1] = u8(index >> 8)
        if index > 0 {
            nodes[index].parent = &nodes[index - 1]
            nodes[index - 1].next_in_registry = &nodes[index]
        }
    }
    nodes[len(nodes) - 1].stable_id = leaf_id
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.library_search_destroy(
        &state^.ui_runtime.library.search)
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.julia_interface^.animation_head = &nodes[0]
    state^.julia_interface^.animation_count = len(nodes)
    search := &state^.ui_runtime.library.search
    search.query_length = 4
    search.generation = 7
    search.index_generation = 11
    result: viewcontent.Search_Query_Result = {
        generation = 7,
        index_generation = 11,
        status = .Ready,
        total_match_count = 1,
        returned_count = 1,
    }
    result.document_keys[0] = search_test_document_key(
        "22222222-2222-4222-8222-222222222222")

    testing.expect(t, library_search_commit_result(state, &result))
    testing.expect(t, search.active)
    testing.expect_value(t, search.visible_id_count, len(nodes))
    testing.expect_value(t, search.visible_ids[0], leaf_id)
    testing.expect(t, !nodes[0].is_expanded)
}

// Verify stale result generations cannot replace accepted display state.
@(test)
library_search_commit_rejects_stale_generation :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    search := &state^.ui_runtime.library.search
    search.generation = 8
    search.index_generation = 12
    search.visible_id_count = 1
    result: viewcontent.Search_Query_Result = {
        generation = 7,
        index_generation = 12,
        status = .Ready,
    }
    testing.expect(t, !library_search_commit_result(state, &result))
    testing.expect_value(t, search.visible_id_count, 1)
}

// Verify accepted results publish counts, generations, and suggestion status.
@(test)
library_search_commit_records_typed_evidence :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.evidence_session.enabled = true
    state^.evidence_session.lanes = evidence_session.ALL_LANES
    state^.evidence_session.required_evidence_complete = true
    evidence_trace.ring_init(&state^.evidence_ring, .Display)
    search := &state^.ui_runtime.library.search
    search^.query_length = 4
    search^.generation = 7
    search^.index_generation = 11
    search^.scenario_correlation = 23
    search^.scenario_correlation_generation = 1
    result: viewcontent.Search_Query_Result = {
        generation = 7,
        index_generation = 11,
        status = .Ready,
        total_match_count = 81,
        returned_count = 64,
        more_available = true,
        suggestion_length = 3,
    }
    copy(result.suggestion_bytes[:], "ray")

    testing.expect(t, library_search_commit_result(state, &result))

    event := state^.evidence_ring.events[0]
    testing.expect_value(t, event.kind,
        evidence_trace.Kind.Library_Search_Committed)
    testing.expect_value(t, event.correlation_kind,
        evidence_trace.Correlation_Kind.Scenario_Action)
    testing.expect_value(t, event.correlation, u64(23))
    testing.expect_value(t, event.generation, u64(1))
    testing.expect_value(t, event.tick, u64(7))
    testing.expect_value(t, event.revision, u64(11))
    testing.expect_value(t, event.payload.counts.first, u32(64))
    testing.expect_value(t, event.payload.counts.second, u32(81))
    testing.expect(t, .Required in event.flags)
    testing.expect(t, .Truncated in event.flags)
    testing.expect(t, .Suggested in event.flags)
}

// Invalid query acceptance clears results without publishing ready-result evidence.
@(test)
library_search_invalid_query_clears_without_commit_evidence :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.evidence_session.enabled = true
    state^.evidence_session.lanes = evidence_session.ALL_LANES
    state^.evidence_session.required_evidence_complete = true
    evidence_trace.ring_init(&state^.evidence_ring, .Display)
    search := &state^.ui_runtime.library.search
    search^.query_length = 4
    search^.generation = 7
    search^.committed_generation = 6
    search^.index_generation = 11
    search^.scenario_correlation = 23
    search^.scenario_correlation_generation = 1
    search^.active = true
    search^.visible_id_count = 1
    search^.total_match_count = 9
    result: viewcontent.Search_Query_Result = {
        generation = 7,
        index_generation = 11,
        status = .Invalid_Query,
    }

    testing.expect(t, library_search_commit_result(state, &result))
    testing.expect(t, search^.invalid_query && !search^.active)
    testing.expect_value(t, search^.visible_id_count, 0)
    testing.expect_value(t, search^.total_match_count, u32(0))
    testing.expect_value(t, search^.committed_generation, u64(6))
    testing.expect_value(t, search^.scenario_correlation, u64(23))
    testing.expect_value(t, state^.evidence_ring.count, 0)
    testing.expect_value(t, state^.evidence_session.event_count, 0)
}

// Verify debounce waits for elapsed time while explicit submit is immediate.
@(test)
library_search_debounce_and_submit_timing :: proc(t: ^testing.T) {
    search: viewmodel.Library_Search_State = {
        query_length = 4,
        query_dirty = true,
        debounce_remaining_seconds = 0.175,
    }
    testing.expect(t, !library_search_debounce_ready(&search, 0.1))
    testing.expect(t, library_search_debounce_ready(&search, 0.075))
    search.debounce_remaining_seconds = 1
    search.submit_requested = true
    testing.expect(t, library_search_debounce_ready(&search, 0))
}

// Content replacement invalidates old projections and immediately reissues retained intent.
@(test)
library_search_requeries_after_content_publication :: proc(t: ^testing.T) {
    search: viewmodel.Library_Search_State = {
        query_length = 4,
        generation = 8,
        index_generation = 12,
        active = true,
        visible_id_count = 2,
        suggestion_length = 3,
    }
    copy(search.query[:], "line")
    library_search_content_generation_changed(&search, 13)
    testing.expect_value(t, search.index_generation, u64(13))
    testing.expect_value(t, search.generation, u64(9))
    testing.expect_value(t, string(search.query[:search.query_length]), "line")
    testing.expect(t, search.query_dirty && !search.active)
    testing.expect_value(t, search.visible_id_count, 0)
    testing.expect_value(t, search.suggestion_length, 0)
    testing.expect(t, library_search_debounce_ready(&search, 0))
    library_search_content_generation_changed(&search, 13)
    testing.expect_value(t, search.generation, u64(9))
}

// Verify the packaged index reaches display-owned tree identity through the real worker.
@(test)
library_search_packaged_index_commits_visible_node :: proc(t: ^testing.T) {
    cwd, cwd_err := os.get_working_directory(context.temp_allocator)
    testing.expect(t, cwd_err == nil)
    bin_dir, bin_join_err := filepath.join(
        []string{cwd, "bin"}, context.allocator)
    testing.expect(t, bin_join_err == nil)
    defer delete(bin_dir)
    asset_config := files.make_asset_root_config(bin_dir, context.allocator)
    defer files.destroy_asset_root_config(&asset_config, context.allocator)
    asset, asset_ok := files.packaged_content_asset_with_config(
        &asset_config, context.allocator)
    defer delete(asset.database_path, context.allocator)
    defer delete(asset.corpus_fingerprint, context.allocator)
    testing.expect(t, asset_ok)
    service := viewcontent.content_service_create(
        asset.database_path, asset.corpus_fingerprint)
    testing.expect(t, service != nil)
    if service == nil {
       return
    }
    defer viewcontent.content_service_destroy_owned(service)
    library_search_assert_packaged_fixtures(t, service)
}

// Materialize the worker generation and validate every packaged search fixture.
library_search_assert_packaged_fixtures :: proc(
    t: ^testing.T, service: ^viewcontent.Content_Service) {
    registry_state := new(core.Euclid_General_State, context.allocator)
    defer free(registry_state, context.allocator)
    defer bridge.destroy_julia_interface_resources(registry_state)
    registry := &registry_state^.julia_interface_slots[0]
    registry_state^.julia_interface = registry
    generation := viewcontent.content_service_generation(service)
    testing.expect(t, generation != nil)
    if generation == nil {
        return
    }
    testing.expect(t,
        bridge_animation.content_generation_materialize(registry, generation))

    for fixture, index in LIBRARY_SEARCH_QUALITY_FIXTURES {
        library_search_quality_fixture_matches(
            t, service, registry, fixture, u64(index + 1))
    }
}
