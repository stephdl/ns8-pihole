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
        <NsInlineNotification
          kind="info"
          :title="$t('settings.no_dhcp_server')"
          :description="$t('settings.no_dhcp_server_description')"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-tile light>
          <cv-form @submit.prevent="configureModule">
            <cv-text-input
              :label="$t('settings.pihole_fqdn')"
              placeholder="pihole.example.org"
              v-model.trim="host"
              class="mg-bottom"
              :invalid-message="$t(error.host)"
              :disabled="
                loading.getConfiguration ||
                loading.configureModule ||
                (dns_ports_bound && !pihole_is_configured)
              "
              ref="host"
            >
            </cv-text-input>
            <cv-toggle
              value="letsEncrypt"
              :label="$t('settings.lets_encrypt')"
              v-model="isLetsEncryptEnabled"
              :disabled="
                loading.getConfiguration ||
                loading.configureModule ||
                (dns_ports_bound && !pihole_is_configured)
              "
              class="mg-bottom"
            >
              <template slot="text-left">{{
                $t("settings.disabled")
              }}</template>
              <template slot="text-right">{{
                $t("settings.enabled")
              }}</template>
            </cv-toggle>
            <cv-toggle
              value="httpToHttps"
              :label="$t('settings.http_to_https')"
              v-model="isHttpToHttpsEnabled"
              :disabled="
                loading.getConfiguration ||
                loading.configureModule ||
                (dns_ports_bound && !pihole_is_configured)
              "
              class="mg-bottom"
            >
              <template slot="text-left">{{
                $t("settings.disabled")
              }}</template>
              <template slot="text-right">{{
                $t("settings.enabled")
              }}</template>
            </cv-toggle>
            <NsToggle
              value="recursiveResolution"
              :label="$t('settings.recursive_resolution')"
              v-model="isRecursiveResolutionEnabled"
              :disabled="
                loading.getConfiguration ||
                loading.configureModule ||
                (dns_ports_bound && !pihole_is_configured)
              "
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
            />
            <!-- a validation error focuses this ref, and NsToggle has no focus() -->
            <div ref="dot_enabled" tabindex="-1">
              <NsToggle
                value="dnsOverTls"
                :label="$t('settings.dns_over_tls')"
                v-model="isDotEnabled"
                :disabled="
                  loading.getConfiguration ||
                  loading.configureModule ||
                  (dns_ports_bound && !pihole_is_configured) ||
                  (dot_port_bound && !isDotEnabled)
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
              />
              <NsInlineNotification
                v-if="isDotEnabled && !isLetsEncryptEnabled"
                kind="warning"
                :title="$t('settings.dns_over_tls_lets_encrypt_title')"
                :description="
                  $t('settings.dns_over_tls_lets_encrypt_description')
                "
                :showCloseButton="false"
                lowContrast
              />
              <NsInlineNotification
                v-if="error.dot_enabled"
                kind="error"
                :title="$t('settings.dns_over_tls')"
                :description="error.dot_enabled"
                :showCloseButton="false"
                lowContrast
              />
            </div>
            <NsToggle
              v-if="pihole_is_configured"
              key="changeWebpassword"
              value="changeWebpassword"
              :label="$t('settings.change_webpassword')"
              v-model="isChangePassword"
              :disabled="loading.getConfiguration || loading.configureModule"
              class="mg-bottom"
            >
              <template slot="text-left">{{
                $t("settings.disabled")
              }}</template>
              <template slot="text-right">{{
                $t("settings.enabled")
              }}</template>
            </NsToggle>
            <NsPasswordInput
              v-if="isPasswordActive"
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
              :disabled="
                loading.getConfiguration ||
                loading.configureModule ||
                (dns_ports_bound && !pihole_is_configured)
              "
              @passwordValidation="onPasswordValidation"
              class="mg-bottom"
            />
            <!-- advanced options -->
            <!-- <cv-accordion ref="accordion" class="maxwidth mg-bottom">
              <cv-accordion-item :open="toggleAccordion[0]">
                <template slot="title">{{ $t("settings.advanced") }}</template>
                <template slot="content">
                </template>
              </cv-accordion-item>
            </cv-accordion> -->
            <cv-row v-if="error.configureModule">
              <cv-column>
                <NsInlineNotification
                  kind="error"
                  :title="$t('action.configure-module')"
                  :description="error.configureModule"
                  :showCloseButton="false"
                />
              </cv-column>
            </cv-row>
            <NsButton
              kind="primary"
              :icon="Save20"
              :loading="loading.configureModule"
              :disabled="
                loading.getConfiguration ||
                loading.configureModule ||
                (dns_ports_bound && !pihole_is_configured)
              "
              >{{ $t("settings.save") }}</NsButton
            >
          </cv-form>
        </cv-tile>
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
      isHttpToHttpsEnabled: true,
      isRecursiveResolutionEnabled: false,
      isDotEnabled: false,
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
      },
    };
  },
  computed: {
    ...mapState(["instanceName", "core", "appName"]),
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
      this.isLetsEncryptEnabled = config.lets_encrypt;
      this.isHttpToHttpsEnabled = config.http2https;
      this.isRecursiveResolutionEnabled = config.recursive_resolution;
      this.isDotEnabled = config.dot_enabled;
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

.maxwidth {
  max-width: 38rem;
}
</style>
