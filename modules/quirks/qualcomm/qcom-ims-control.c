/* SPDX-License-Identifier: GPL-2.0-or-later */
#include <libqmi-glib.h>
#include <libqrtr-glib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static GMainLoop *loop;
static GAsyncResult *result;
static GError *error;

static void done(GObject *source, GAsyncResult *reply, gpointer data)
{
    (void)source;
    (void)data;
    result = g_object_ref(reply);
    g_main_loop_quit(loop);
}

static GAsyncResult *wait_result(void)
{
    g_main_loop_run(loop);
    return result;
}

static void check(void)
{
    if (error) {
        g_printerr("%s\n", error->message);
        exit(EXIT_FAILURE);
    }
    g_clear_object(&result);
}

static QmiClient *allocate(QmiDevice *device, QmiService service)
{
    qmi_device_allocate_client(device, service, QMI_CID_NONE, 10, NULL, done, NULL);
    QmiClient *client = qmi_device_allocate_client_finish(device, wait_result(), &error);
    check();
    return client;
}

static void release(QmiDevice *device, QmiClient *client)
{
    qmi_device_release_client(device, client, QMI_DEVICE_RELEASE_CLIENT_FLAGS_RELEASE_CID,
                              10, NULL, done, NULL);
    qmi_device_release_client_finish(device, wait_result(), &error);
    check();
    g_object_unref(client);
}

static QmiMessage *command(QmiDevice *device, QmiMessage *message)
{
    qmi_device_command_full(device, message, NULL, 10, NULL, done, NULL);
    QmiMessage *response = qmi_device_command_full_finish(device, wait_result(), &error);
    check();
    guint16 length;
    const guint8 *value = qmi_message_get_raw_tlv(response, 0x02, &length);
    if (!value || length != 4 || value[0] || value[1]) {
        g_autofree gchar *decoded = qmi_message_get_printable_full(response, NULL, NULL);
        g_printerr("IMS command failed:\n%s", decoded);
        exit(EXIT_FAILURE);
    }
    return response;
}

static QmiMessage *ims_message(QmiClient *client, guint16 id)
{
    return qmi_message_new(QMI_SERVICE_IMS, qmi_client_get_cid(client),
                           qmi_client_get_next_transaction_id(client), id);
}

static void configure_ims(QmiDevice *device, QmiClient *client, gboolean enabled)
{
    g_autoptr(QmiMessageImsSetImsServicesEnabledSettingInput) settings =
        qmi_message_ims_set_ims_services_enabled_setting_input_new();
    qmi_message_ims_set_ims_services_enabled_setting_input_set_ims_voice_over_lte_enable(settings, enabled, &error);
    check();
    qmi_message_ims_set_ims_services_enabled_setting_input_set_ims_service_enabled(settings, enabled, &error);
    check();
    qmi_client_ims_set_ims_services_enabled_setting(QMI_CLIENT_IMS(client), settings, 10, NULL, done, NULL);
    g_autoptr(QmiMessageImsSetImsServicesEnabledSettingOutput) output =
        qmi_client_ims_set_ims_services_enabled_setting_finish(QMI_CLIENT_IMS(client), wait_result(), &error);
    check();
    qmi_message_ims_set_ims_services_enabled_setting_output_get_result(output, &error);
    check();

    /* libqmi 1.38 lacks the operator service mask setter. Use the QMI TLV
     * documented by OpenIMSd: IMS Set Services Enabled Setting, 0x13 (u64).
     * https://gitlab.nura.eco/modem/openimsd/libqmi/-/blob/b683efb4716dd512e74456cfee8085058fd95598/data/qmi-service-ims.json
     */
    QmiMessage *message = ims_message(client, 0x008f);
    guint64 mask = GUINT64_TO_LE(enabled ? 3 : 0);
    qmi_message_add_raw_tlv(message, 0x13, (guint8 *)&mask, sizeof(mask), &error);
    check();
    QmiMessage *response = command(device, message);
    qmi_message_unref(response);
    qmi_message_unref(message);
}

static void show_ims(QmiDevice *device, QmiClient *client)
{
    QmiMessage *message = ims_message(client, 0x0090);
    QmiMessage *response = command(device, message);
    guint16 length;
    const guint8 *voice = qmi_message_get_raw_tlv(response, 0x11, &length);
    printf("IMS voice: %s\n", voice && length == 1 ? (*voice ? "enabled" : "disabled") : "unknown");
    const guint8 *mask = qmi_message_get_raw_tlv(response, 0x14, &length);
    if (mask && length == sizeof(guint64)) {
        guint64 value;
        memcpy(&value, mask, sizeof(value));
        printf("IMS operator service mask: 0x%" G_GINT64_MODIFIER "x\n", GUINT64_FROM_LE(value));
    }
    qmi_message_unref(response);
    qmi_message_unref(message);
}

static void voice_preference(QmiDevice *device, int operation)
{
    QmiClient *client = allocate(device, QMI_SERVICE_NAS);
    if (operation != 0) {
        g_autoptr(QmiMessageNasSetSystemSelectionPreferenceInput) preference =
            qmi_message_nas_set_system_selection_preference_input_new();
        qmi_message_nas_set_system_selection_preference_input_set_voice_domain_preference(
            preference, operation > 0 ? QMI_NAS_VOICE_DOMAIN_PREFERENCE_PS_PREFERRED : QMI_NAS_VOICE_DOMAIN_PREFERENCE_CS_PREFERRED, &error);
        check();
        qmi_message_nas_set_system_selection_preference_input_set_change_duration(
            preference, QMI_NAS_CHANGE_DURATION_POWER_CYCLE, &error);
        check();
        qmi_client_nas_set_system_selection_preference(QMI_CLIENT_NAS(client), preference, 10, NULL, done, NULL);
        g_autoptr(QmiMessageNasSetSystemSelectionPreferenceOutput) output =
            qmi_client_nas_set_system_selection_preference_finish(QMI_CLIENT_NAS(client), wait_result(), &error);
        check();
        qmi_message_nas_set_system_selection_preference_output_get_result(output, &error);
        check();
    }
    qmi_client_nas_get_system_selection_preference(QMI_CLIENT_NAS(client), NULL, 10, NULL, done, NULL);
    g_autoptr(QmiMessageNasGetSystemSelectionPreferenceOutput) output =
        qmi_client_nas_get_system_selection_preference_finish(QMI_CLIENT_NAS(client), wait_result(), &error);
    check();
    qmi_message_nas_get_system_selection_preference_output_get_result(output, &error);
    check();
    QmiNasVoiceDomainPreference preference;
    if (qmi_message_nas_get_system_selection_preference_output_get_voice_domain_preference(output, &preference, NULL))
        printf("Voice domain: %s\n", qmi_nas_voice_domain_preference_get_string(preference));
    release(device, client);
}

static void registration(QmiDevice *device)
{
    QmiClient *client = allocate(device, QMI_SERVICE_IMSA);
    g_autoptr(QmiMessageImsaBindInput) bind = qmi_message_imsa_bind_input_new();
    qmi_message_imsa_bind_input_set_binding(bind, 0, &error);
    check();
    qmi_client_imsa_bind(QMI_CLIENT_IMSA(client), bind, 10, NULL, done, NULL);
    g_autoptr(QmiMessageImsaBindOutput) bound = qmi_client_imsa_bind_finish(QMI_CLIENT_IMSA(client), wait_result(), &error);
    check();
    qmi_message_imsa_bind_output_get_result(bound, &error);
    check();
    qmi_client_imsa_get_ims_registration_status(QMI_CLIENT_IMSA(client), NULL, 10, NULL, done, NULL);
    g_autoptr(QmiMessageImsaGetImsRegistrationStatusOutput) status =
        qmi_client_imsa_get_ims_registration_status_finish(QMI_CLIENT_IMSA(client), wait_result(), &error);
    check();
    qmi_message_imsa_get_ims_registration_status_output_get_result(status, &error);
    check();
    QmiImsaImsRegistrationStatus state;
    if (qmi_message_imsa_get_ims_registration_status_output_get_ims_registration_status(status, &state, NULL))
        printf("IMS registration: %s\n", qmi_imsa_ims_registration_status_get_string(state));
    QmiImsaRegistrationTechnology technology;
    if (qmi_message_imsa_get_ims_registration_status_output_get_ims_registration_technology(status, &technology, NULL))
        printf("IMS registration technology: %s\n", qmi_imsa_registration_technology_get_string(technology));
    release(device, client);
}

static void call_status(QmiDevice *device)
{
    QmiClient *client = allocate(device, QMI_SERVICE_VOICE);
    qmi_client_voice_get_all_call_info(QMI_CLIENT_VOICE(client), NULL, 10, NULL, done, NULL);
    g_autoptr(QmiMessageVoiceGetAllCallInfoOutput) output =
        qmi_client_voice_get_all_call_info_finish(QMI_CLIENT_VOICE(client), wait_result(), &error);
    check();
    qmi_message_voice_get_all_call_info_output_get_result(output, &error);
    check();
    GArray *calls;
    if (qmi_message_voice_get_all_call_info_output_get_call_information(output, &calls, NULL) && calls->len > 0) {
        for (guint i = 0; i < calls->len; i++) {
            QmiMessageVoiceGetAllCallInfoOutputCallInformationCall call =
                g_array_index(calls, QmiMessageVoiceGetAllCallInfoOutputCallInformationCall, i);
            printf("Call %u: %s, %s, %s\n", call.id,
                   qmi_voice_call_state_get_string(call.state),
                   qmi_voice_call_type_get_string(call.type),
                   qmi_voice_call_mode_get_string(call.mode));
        }
    } else {
        puts("No call information reported");
    }
    release(device, client);
}

typedef struct {
    QmiIndicationPdcGetSelectedConfigOutput *output;
    gboolean waiting;
    guint timeout_id;
} PdcSelection;

static void selected_config(QmiClientPdc *client,
                            QmiIndicationPdcGetSelectedConfigOutput *output,
                            PdcSelection *selection)
{
    (void)client;
    guint32 token;
    if (!qmi_indication_pdc_get_selected_config_output_get_token(output, &token, NULL) || token != 42)
        return;
    if (selection->output)
        return;
    selection->output = qmi_indication_pdc_get_selected_config_output_ref(output);
    if (selection->waiting)
        g_main_loop_quit(loop);
}

static gboolean selected_timeout(gpointer data)
{
    PdcSelection *selection = data;
    selection->timeout_id = 0;
    g_main_loop_quit(loop);
    return G_SOURCE_REMOVE;
}

static int profile_status(QmiDevice *device)
{
    QmiClient *client = allocate(device, QMI_SERVICE_PDC);
    PdcSelection selection = { 0 };
    gulong handler = g_signal_connect(client, "get-selected-config", G_CALLBACK(selected_config), &selection);
    g_autoptr(QmiMessagePdcGetSelectedConfigInput) request = qmi_message_pdc_get_selected_config_input_new();
    qmi_message_pdc_get_selected_config_input_set_config_type(request, QMI_PDC_CONFIGURATION_TYPE_SOFTWARE, &error);
    check();
    qmi_message_pdc_get_selected_config_input_set_token(request, 42, &error);
    check();
    qmi_client_pdc_get_selected_config(QMI_CLIENT_PDC(client), request, 10, NULL, done, NULL);
    g_autoptr(QmiMessagePdcGetSelectedConfigOutput) response =
        qmi_client_pdc_get_selected_config_finish(QMI_CLIENT_PDC(client), wait_result(), &error);
    check();
    qmi_message_pdc_get_selected_config_output_get_result(response, &error);
    check();
    if (!selection.output) {
        selection.waiting = TRUE;
        selection.timeout_id = g_timeout_add_seconds(8, selected_timeout, &selection);
        g_main_loop_run(loop);
        selection.waiting = FALSE;
        if (selection.timeout_id)
            g_source_remove(selection.timeout_id);
    }
    g_signal_handler_disconnect(client, handler);
    int status = EXIT_FAILURE;
    guint16 indication_result;
    GArray *id;
    if (selection.output &&
        qmi_indication_pdc_get_selected_config_output_get_indication_result(selection.output, &indication_result, NULL) &&
        indication_result == 0 &&
        qmi_indication_pdc_get_selected_config_output_get_active_id(selection.output, &id, NULL) && id->len > 0) {
        printf("Active profile: ");
        for (guint i = 0; i < id->len; i++)
            printf("%s%02X", i ? ":" : "", g_array_index(id, guint8, i));
        puts("");
        status = EXIT_SUCCESS;
    } else {
        g_printerr("Unable to read active PDC profile\n");
    }
    if (selection.output)
        qmi_indication_pdc_get_selected_config_output_unref(selection.output);
    release(device, client);
    return status;
}

int main(int argc, char **argv)
{
    int operation = 0;
    if (argc != 2 || (strcmp(argv[1], "status") && strcmp(argv[1], "enable") && strcmp(argv[1], "disable") && strcmp(argv[1], "call-status") && strcmp(argv[1], "profile-status"))) {
        fprintf(stderr, "Usage: %s status|enable|disable|call-status|profile-status\n", argv[0]);
        return EXIT_FAILURE;
    }
    if (!strcmp(argv[1], "enable")) operation = 1;
    if (!strcmp(argv[1], "disable")) operation = -1;

    loop = g_main_loop_new(NULL, FALSE);
    qrtr_bus_new(1000, NULL, done, NULL);
    g_autoptr(QrtrBus) bus = qrtr_bus_new_finish(wait_result(), &error);
    check();
    qrtr_bus_wait_for_node(bus, 0, 5000, NULL, done, NULL);
    g_autoptr(QrtrNode) node = qrtr_bus_wait_for_node_finish(bus, wait_result(), &error);
    check();
    qmi_device_new_from_node(node, NULL, done, NULL);
    g_autoptr(QmiDevice) device = qmi_device_new_from_node_finish(wait_result(), &error);
    check();
    qmi_device_open(device, QMI_DEVICE_OPEN_FLAGS_NONE, 10, NULL, done, NULL);
    qmi_device_open_finish(device, wait_result(), &error);
    check();

    if (!strcmp(argv[1], "profile-status")) {
        int status = profile_status(device);
        g_main_loop_unref(loop);
        return status;
    }
    if (!strcmp(argv[1], "call-status")) {
        call_status(device);
        g_main_loop_unref(loop);
        return EXIT_SUCCESS;
    }

    QmiClient *client = allocate(device, QMI_SERVICE_IMS);
    g_autoptr(QmiMessageImsBindInput) bind = qmi_message_ims_bind_input_new();
    qmi_message_ims_bind_input_set_binding(bind, 0, &error);
    check();
    qmi_client_ims_bind(QMI_CLIENT_IMS(client), bind, 10, NULL, done, NULL);
    g_autoptr(QmiMessageImsBindOutput) bound = qmi_client_ims_bind_finish(QMI_CLIENT_IMS(client), wait_result(), &error);
    check();
    qmi_message_ims_bind_output_get_result(bound, &error);
    check();
    if (operation != 0)
        configure_ims(device, client, operation > 0);
    show_ims(device, client);
    release(device, client);
    voice_preference(device, operation);
    registration(device);
    g_main_loop_unref(loop);
    return EXIT_SUCCESS;
}
