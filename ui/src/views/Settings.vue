<!--
  Copyright (C) 2022 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <cv-grid fullWidth>
    <cv-row>
      <cv-column class="page-title">
        <h2>{{ $t("settings.title") }}</h2>
      </cv-column>
    </cv-row>
    <cv-row v-if="error.getConfiguration">
      <cv-column>
        <NsInlineNotification
          kind="error"
          :title="$t('action.get-configuration')"
          :description="error.getConfiguration"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row v-if="dns_ports_bound && !pihole_is_configured">
      <cv-column>
        <NsInlineNotification
          kind="warning"
          :title="$t('settings.dns_server_is_running')"
          :description="$t('settings.dns_server_is_running_description')"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-form @submit.prevent="configureModule">
          <!-- web access -->
          <cv-tile light class="settings-section">
            <div class="section-intro">
              <h3>{{ $t("settings.section_web_access") }}</h3>
              <p>{{ $t("settings.section_web_access_description") }}</p>
            </div>
            <div class="section-body">
              <cv-text-input
                :label="$t('settings.pihole_fqdn')"
                placeholder="pihole.example.org"
                v-model.trim="host"
                :invalid-message="$t(error.host)"
                :disabled="isFormDisabled"
                class="mg-bottom maxwidth"
                ref="host"
              >
              </cv-text-input>
              <NsToggle
                value="letsEncrypt"
                :label="core.$t('apps_lets_encrypt.request_https_certificate')"
                v-model="isLetsEncryptEnabled"
                :disabled="isFormDisabled"
                class="mg-bottom"
              >
                <template #tooltip>
                  <div class="mg-bottom-sm">
                    {{ core.$t("apps_lets_encrypt.lets_encrypt_tips") }}
                  </div>
                  <div class="mg-bottom-sm">
                    <cv-link @click="goToCertificates">
                      {{ core.$t("apps_lets_encrypt.go_to_tls_certificates") }}
                    </cv-link>
                  </div>
                </template>
                <template slot="text-left">{{
                  $t("settings.disabled")
                }}</template>
                <template slot="text-right">{{
                  $t("settings.enabled")
                }}</template>
              </NsToggle>
              <NsToggle
                value="httpToHttps"
                :label="$t('settings.http_to_https')"
                v-model="isHttpToHttpsEnabled"
                :disabled="isFormDisabled"
              >
                <template slot="text-left">{{
                  $t("settings.disabled")
                }}</template>
                <template slot="text-right">{{
                  $t("settings.enabled")
                }}</template>
              </NsToggle>
            </div>
          </cv-tile>
          <!-- dns -->
          <cv-tile light class="settings-section">
            <div class="section-intro">
              <h3>{{ $t("settings.section_dns") }}</h3>
              <p>{{ $t("settings.dns_section_description") }}</p>
            </div>
            <div class="section-body">
              <NsToggle
                value="recursiveResolution"
                :label="$t('settings.recursive_resolution')"
                v-model="isRecursiveResolutionEnabled"
                :disabled="isFormDisabled"
                class="mg-bottom"
              >
                <template slot="tooltip">{{
                  $t("settings.recursive_resolution_helper")
                }}</template>
                <template slot="text-left">{{
                  $t("settings.disabled")
                }}</template>
                <template slot="text-right">{{
                  $t("settings.enabled")
                }}</template>
              </NsToggle>
              <NsInlineNotification
                v-if="isRecursiveResolutionEnabled"
                kind="warning"
                :title="$t('settings.recursive_resolution_overwrite_title')"
                :description="
                  $t('settings.recursive_resolution_overwrite_description')
                "
                :showCloseButton="false"
                lowContrast
                class="maxwidth"
              />
              <!-- a validation error focuses this ref, and NsToggle has no focus() -->
              <div ref="dot_enabled" tabindex="-1">
                <NsToggle
                  value="dnsOverTls"
                  :label="$t('settings.dns_over_tls')"
                  v-model="isDotEnabled"
                  :disabled="
                    isFormDisabled || (dot_port_bound && !isDotEnabled)
                  "
                  class="mg-bottom"
                >
                  <template slot="tooltip">{{
                    $t("settings.dns_over_tls_helper")
                  }}</template>
                  <template slot="text-left">{{
                    $t("settings.disabled")
                  }}</template>
                  <template slot="text-right">{{
                    $t("settings.enabled")
                  }}</template>
                </NsToggle>
                <NsInlineNotification
                  v-if="dot_port_bound && !isDotEnabled"
                  kind="warning"
                  :title="$t('settings.dot_port_bound')"
                  :description="$t('settings.dot_port_bound_description')"
                  :showCloseButton="false"
                  class="maxwidth"
                />
                <NsInlineNotification
                  v-if="isDotCertificateMissing"
                  kind="warning"
                  :title="$t('settings.dns_over_tls_certificate_title')"
                  :description="
                    $t('settings.dns_over_tls_certificate_description')
                  "
                  :showCloseButton="false"
                  lowContrast
                  class="maxwidth"
                />
                <NsInlineNotification
                  v-if="error.dot_enabled"
                  kind="error"
                  :title="$t('settings.dns_over_tls')"
                  :description="error.dot_enabled"
                  :showCloseButton="false"
                  lowContrast
                  class="maxwidth"
                />
              </div>
              <div ref="dns_any_network" tabindex="-1">
                <NsToggle
                  value="dnsAnyNetwork"
                  :label="$t('settings.dns_any_network')"
                  v-model="isDnsAnyNetwork"
                  :disabled="isFormDisabled"
                  class="mg-bottom"
                >
                  <template slot="tooltip">{{
                    $t("settings.dns_any_network_helper")
                  }}</template>
                  <template slot="text-left">{{
                    $t("settings.disabled")
                  }}</template>
                  <template slot="text-right">{{
                    $t("settings.enabled")
                  }}</template>
                </NsToggle>
                <NsInlineNotification
                  v-if="error.dns_any_network"
                  kind="error"
                  :title="$t('settings.dns_any_network')"
                  :description="error.dns_any_network"
                  :showCloseButton="false"
                  lowContrast
                  class="maxwidth"
                />
              </div>
            </div>
          </cv-tile>
          <!-- web admin password -->
          <cv-tile light class="settings-section">
            <div class="section-intro">
              <h3>{{ $t("settings.section_webpassword") }}</h3>
              <p>{{ $t("settings.section_webpassword_description") }}</p>
            </div>
            <div class="section-body">
              <div
                v-if="pihole_is_configured && !isChangePassword"
                class="mg-bottom"
              >
                <div class="bx--label">{{ $t("settings.auth_password") }}</div>
                <div class="password-row">
                  <span aria-hidden="true">••••••••</span>
                  <NsButton
                    type="button"
                    kind="ghost"
                    :icon="Password20"
                    :disabled="isFormDisabled"
                    @click="startPasswordChange"
                    >{{ $t("settings.change_webpassword") }}</NsButton
                  >
                </div>
              </div>
              <template v-if="isPasswordActive">
                <NsPasswordInput
                  key="webpassword"
                  v-model="webpassword"
                  :newPasswordLabel="$t('settings.auth_password')"
                  :confirmPasswordLabel="$t('settings.webpassword_confirm')"
                  :newPasswordInvalidMessage="$t(error.webpassword)"
                  :confirmPasswordInvalidMessage="$t(error.webpassword_confirm)"
                  :passwordHideLabel="core.$t('password.hide_password')"
                  :passwordShowLabel="core.$t('password.show_password')"
                  :lengthLabel="core.$t('password.long_enough')"
                  :lowercaseLabel="core.$t('password.lowercase_letter')"
                  :uppercaseLabel="core.$t('password.uppercase_letter')"
                  :numberLabel="core.$t('password.number')"
                  :symbolLabel="core.$t('password.symbol')"
                  :equalLabel="core.$t('password.equal')"
                  :focus="focusPasswordField"
                  :minLength="8"
                  :disabled="isFormDisabled"
                  @passwordValidation="onPasswordValidation"
                  class="mg-bottom maxwidth"
                />
                <NsButton
                  v-if="pihole_is_configured"
                  type="button"
                  kind="ghost"
                  :disabled="isFormDisabled"
                  @click="isChangePassword = false"
                  >{{ $t("settings.cancel_webpassword_change") }}</NsButton
                >
              </template>
            </div>
          </cv-tile>
          <NsInlineNotification
            v-if="error.configureModule"
            kind="error"
            :title="$t('action.configure-module')"
            :description="error.configureModule"
            :showCloseButton="false"
          />
          <div class="save-bar">
            <NsButton
              kind="primary"
              :icon="Save20"
              :loading="loading.configureModule"
              :disabled="isSaveDisabled"
              >{{ $t("settings.save") }}</NsButton
            >
          </div>
        </cv-form>
      </cv-column>
    </cv-row>
  </cv-grid>
</template>

<script>
import to from "await-to-js";
import { mapState } from "vuex";
import {
  QueryParamService,
  UtilService,
  TaskService,
  IconService,
  PageTitleService,
} from "@nethserver/ns8-ui-lib";

export default {
  name: "Settings",
  mixins: [
    TaskService,
    IconService,
    UtilService,
    QueryParamService,
    PageTitleService,
  ],
  pageTitle() {
    return this.$t("settings.title") + " - " + this.appName;
  },
  data() {
    return {
      q: {
        page: "settings",
      },
      urlCheckInterval: null,
      host: "",
      webpassword: "",
      isChangePassword: false,
      passwordValidation: null,
      focusPasswordField: { element: "" },
      pihole_is_configured: false,
      dns_ports_bound: false,
      dot_port_bound: false,
      isLetsEncryptEnabled: false,
      customCertificate: false,
      loadedHost: "",
      isHttpToHttpsEnabled: true,
      isRecursiveResolutionEnabled: false,
      isDotEnabled: false,
      isDnsAnyNetwork: false,
      loading: {
        getConfiguration: false,
        configureModule: false,
      },
      error: {
        getConfiguration: "",
        configureModule: "",
        host: "",
        lets_encrypt: "",
        http2https: "",
        webpassword: "",
        webpassword_confirm: "",
        dot_enabled: "",
        dns_any_network: "",
      },
    };
  },
  computed: {
    ...mapState(["instanceName", "core", "appName"]),
    isFormDisabled() {
      return (
        this.loading.getConfiguration ||
        this.loading.configureModule ||
        (this.dns_ports_bound && !this.pihole_is_configured)
      );
    },
    isDotCertificateMissing() {
      // custom_certificate is for the saved host, so a new host is left to the backend
      return (
        this.isDotEnabled &&
        !this.isLetsEncryptEnabled &&
        !this.customCertificate &&
        (this.host || "").trim() === this.loadedHost
      );
    },
    isSaveDisabled() {
      return (
        this.isFormDisabled ||
        this.isDotCertificateMissing ||
        !(this.host || "").trim()
      );
    },
    isPasswordActive() {
      // before the configuration loads every instance looks unconfigured
      if (this.loading.getConfiguration) {
        return false;
      }
      return !this.pihole_is_configured || this.isChangePassword;
    },
  },
  watch: {
    isChangePassword() {
      this.webpassword = "";
      this.error.webpassword = "";
      this.error.webpassword_confirm = "";
    },
    // the server error is stale once either toggle it depends on changes
    isDotEnabled() {
      this.error.dot_enabled = "";
    },
    isLetsEncryptEnabled() {
      this.error.dot_enabled = "";
    },
  },
  created() {
    this.getConfiguration();
  },
  beforeRouteEnter(to, from, next) {
    next((vm) => {
      vm.watchQueryData(vm);
      vm.urlCheckInterval = vm.initUrlBindingForApp(vm, vm.q.page);
    });
  },
  beforeRouteLeave(to, from, next) {
    clearInterval(this.urlCheckInterval);
    next();
  },
  methods: {
    goToCertificates() {
      this.core.$router.push("/settings/tls-certificates");
    },
    startPasswordChange() {
      this.isChangePassword = true;
      this.$nextTick(() => {
        this.focusPasswordField = { element: "newPassword" };
      });
    },
    onPasswordValidation(validation) {
      this.passwordValidation = validation;
    },
    async getConfiguration() {
      this.loading.getConfiguration = true;
      this.error.getConfiguration = "";
      const taskAction = "get-configuration";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.getConfigurationAborted
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.getConfigurationCompleted
      );

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          extra: {
            title: this.$t("action." + taskAction),
            isNotificationHidden: true,
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.getConfiguration = this.getErrorMessage(err);
        this.loading.getConfiguration = false;
        return;
      }
    },
    getConfigurationAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.getConfiguration = this.$t("error.generic_error");
      this.loading.getConfiguration = false;
    },
    getConfigurationCompleted(taskContext, taskResult) {
      const config = taskResult.output;
      this.host = config.host;
      this.loadedHost = (config.host || "").trim();
      this.customCertificate = config.custom_certificate;
      this.isLetsEncryptEnabled = config.lets_encrypt;
      this.isHttpToHttpsEnabled = config.http2https;
      this.isRecursiveResolutionEnabled = config.recursive_resolution;
      this.isDotEnabled = config.dot_enabled;
      this.isDnsAnyNetwork = config.dns_any_network;
      this.pihole_is_configured = config.pihole_is_configured;
      this.dns_ports_bound = config.dns_ports_bound;
      this.dot_port_bound = config.dot_port_bound;
      // The password is never read back
      this.webpassword = "";
      this.isChangePassword = false;
      this.loading.getConfiguration = false;
      this.focusElement("host");
    },
    validateConfigureModule() {
      this.clearErrors(this);

      let isValidationOk = true;
      if (!this.host) {
        this.error.host = "common.required";

        if (isValidationOk) {
          this.focusElement("host");
        }
        isValidationOk = false;
      }
      if (this.isPasswordActive) {
        const v = this.passwordValidation;
        const isStrong =
          v &&
          v.isLengthOk &&
          v.isLowercaseOk &&
          v.isUppercaseOk &&
          v.isNumberOk &&
          v.isSymbolOk;
        if (!isStrong) {
          this.error.webpassword = "settings.webpassword_too_weak";
          if (isValidationOk) {
            this.focusPasswordField = { element: "newPassword" };
          }
          isValidationOk = false;
        } else if (!v.isEqualOk) {
          this.error.webpassword_confirm = "settings.webpassword_mismatch";
          if (isValidationOk) {
            this.focusPasswordField = { element: "confirmPassword" };
          }
          isValidationOk = false;
        }
      }
      return isValidationOk;
    },
    configureModuleValidationFailed(validationErrors) {
      this.loading.configureModule = false;
      let focusAlreadySet = false;

      for (const validationError of validationErrors) {
        const param = validationError.parameter;
        // set i18n error message
        this.error[param] = this.$t("settings." + validationError.error);

        if (!focusAlreadySet) {
          this.focusElement(param);
          focusAlreadySet = true;
        }
      }
    },
    async configureModule() {
      this.error.test_imap = false;
      this.error.test_smtp = false;
      const isValidationOk = this.validateConfigureModule();
      if (!isValidationOk) {
        return;
      }

      this.loading.configureModule = true;
      const taskAction = "configure-module";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.configureModuleAborted
      );

      // register to task validation
      this.core.$root.$once(
        `${taskAction}-validation-failed-${eventId}`,
        this.configureModuleValidationFailed
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.configureModuleCompleted
      );
      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          data: {
            host: this.host,
            lets_encrypt: this.isLetsEncryptEnabled,
            http2https: this.isHttpToHttpsEnabled,
            recursive_resolution: this.isRecursiveResolutionEnabled,
            dot_enabled: this.isDotEnabled,
            dns_any_network: this.isDnsAnyNetwork,
            ...(this.isPasswordActive && { webpassword: this.webpassword }),
          },
          extra: {
            title: this.$t("settings.instance_configuration", {
              instance: this.instanceName,
            }),
            description: this.$t("settings.configuring"),
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.configureModule = this.getErrorMessage(err);
        this.loading.configureModule = false;
        return;
      }
    },
    configureModuleAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.configureModule = this.$t("error.generic_error");
      this.loading.configureModule = false;
    },
    configureModuleCompleted() {
      this.loading.configureModule = false;

      // reload configuration
      this.getConfiguration();
    },
  },
};
</script>

<style scoped lang="scss">
@import "../styles/carbon-utils";

.mg-bottom {
  margin-bottom: $spacing-06;
}

.mg-bottom-sm {
  margin-bottom: $spacing-03;
}

.maxwidth {
  max-width: 38rem;
}

// same layout as the ns8-glpi settings page
.settings-section {
  display: flex;
  flex-wrap: wrap;
  gap: $spacing-05 $spacing-09;
  margin-bottom: $spacing-07;
  padding: $spacing-07;
}

.section-intro {
  flex: 1 1 15rem;

  h3 {
    margin-bottom: $spacing-03;
  }

  p {
    margin-bottom: $spacing-03;
    color: $text-02;
  }
}

.section-body {
  flex: 999 1 30rem;
  min-width: 0;
}

.password-row {
  display: flex;
  align-items: center;
  gap: $spacing-05;
}

.save-bar {
  position: sticky;
  bottom: 0;
  z-index: 1;
  display: flex;
  justify-content: flex-end;
  padding: $spacing-05 $spacing-07;
  background-color: $ui-02;
  border-top: 1px solid $ui-03;
}
</style>
